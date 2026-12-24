const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const Memory = @import("Memory.zig");
const Notices = @import("Notices.zig");
const Player = @import("zeno-player").Player;
const Screen = @import("zeno-screen").Screen;

const power = system.power;
const Plan = core.Timer.Plan;
const Command = core.settings.Command;

/// The sleep timer: it runs on the main loop, not on frames, of which there
/// are none out of sight. It never outlives Zeno.
const Timer = @This();

/// Seconds for which an answer to whether the computer can sleep holds good.
pub const fresh = 3;

gpa: std.mem.Allocator,
io: std.Io,
screen: *Screen,
notices: *Notices,
memory: *Memory,
player: *Player,
/// Called before the computer goes, which may not leave time to.
save: core.Callback,
/// Null until the app listens: before that nothing is asked of the computer.
computer: ?Computer = null,

running: ?core.Timer = null,
ticking: bool = false,
warned: bool = false,
/// One of each kind at a time.
requests: std.EnumArray(std.meta.Tag(power.Order), ?*power.Request) = .initFill(null),
heard: ?Heard = null,
/// The person's own commands, as they are typed.
typed: std.EnumArray(power.Move, nanoui.ui.TextBuffer) = .initFill(.{}),

pub const Computer = struct {
    obey: power.Obey,
    /// Run on any thread when `hear` has something to hear.
    heard: core.Callback,
};

const Heard = struct { move: power.Move, answer: power.Answer, at: f64 };

/// Once the settings are there.
pub fn init(t: *Timer) void {
    for (std.enums.values(power.Move)) |move| t.typed.getPtr(move).set(t.command(move).slice());
}

pub fn deinit(t: *Timer) void {
    for (&t.typed.values) |*text| text.deinit();
}

pub fn plan(t: *const Timer) Plan {
    return t.memory.settings.timer;
}

pub fn setPlan(t: *Timer, wanted: Plan) void {
    t.memory.settings.timer = wanted;
}

/// "" when the system is to be asked.
fn command(t: *Timer, move: power.Move) *Command {
    return switch (move) {
        .sleep => &t.memory.settings.sleep_command,
        .shut_down => &t.memory.settings.shut_down_command,
    };
}

/// Takes what was typed. More than there is room for doesn't go in.
pub fn commandTyped(t: *Timer, move: power.Move) void {
    const text = t.typed.getPtr(move);
    const own = t.command(move);
    if (text.text().len > own.buf.len) text.set(own.slice()) else own.set(text.text());
}

pub fn start(t: *Timer) void {
    t.memory.saveSettings();
    t.running = .start(t.plan(), t.now());
    t.warned = false;
    t.tickLater();
    t.screen.redrawAll();
}

pub fn stop(t: *Timer) void {
    t.running = null;
    t.player.setGain(0);
    t.screen.redrawAll();
}

pub fn extend(t: *Timer) void {
    const timer = if (t.running) |*timer| timer else return;
    timer.extend();
    t.warned = false;
    t.player.setGain(timer.gain());
    t.screen.redrawAll();
}

/// The file has ended, or can't be played, and was the `last` or not. True
/// when the timer lets nothing play after it.
pub fn ended(t: *Timer, last: bool) bool {
    const timer = if (t.running) |*timer| timer else return false;
    if (!timer.ended(last)) return false;
    t.look(t.now());
    return true;
}

fn now(t: *const Timer) f64 {
    return system.clock.evenAsleep(t.io);
}

fn tickLater(t: *Timer) void {
    if (t.ticking) return;
    t.ticking = true;
    t.screen.after(std.time.ms_per_s, .of(t, tick));
}

fn tick(t: *Timer) void {
    t.ticking = false;
    if (t.running == null) return;
    t.look(t.now());
    if (t.running != null) t.tickLater();
}

pub fn look(t: *Timer, at: f64) void {
    const timer = if (t.running) |*timer| timer else return;
    const p = t.player;
    switch (timer.look(at, p.open and !p.paused and !p.ended)) {
        .none => {},
        .changed => {
            t.player.setGain(timer.gain());
            // It may wait for an end again, and its last minute is new then.
            if (timer.due == null) t.warned = false;
            t.screen.redrawAll();
        },
        .last_call => {
            t.player.setGain(timer.gain());
            t.warn(timer.plan.action);
            t.screen.redrawAll();
        },
        .up => t.finish(timer.plan.action),
        .slept => {
            t.stop();
            t.notices.warn("The timer was stopped", "The computer slept in the meantime.");
        },
    }
}

fn finish(t: *Timer, action: core.Timer.Action) void {
    if (t.player.open) t.player.setPaused(true);
    t.stop();
    switch (action) {
        .pause => t.notices.say("Paused by the timer", .{}),
        .quit => t.screen.close(),
        .sleep, .shut_down => {
            t.save.run();
            t.go(moveOf(action).?);
        },
    }
}

fn go(t: *Timer, move: power.Move) void {
    const own = t.command(move);
    t.send(if (isBlank(own)) .{ .go = move } else .{ .run = .{ .move = move, .command = own.* } });
}

fn isBlank(own: *const Command) bool {
    return std.mem.trim(u8, own.slice(), " \t").len == 0;
}

/// The card over the video is seen only by who looks at it, so the desktop is
/// told too, once.
fn warn(t: *Timer, action: core.Timer.Action) void {
    if (t.warned) return;
    t.warned = true;
    t.send(.{ .warn = .{
        .title = switch (moveOf(action) orelse return) {
            .sleep => "The computer sleeps in a minute",
            .shut_down => "The computer shuts down in a minute",
        },
        .detail = "Zeno's timer is running out. Cancel it in Zeno.",
    } });
}

pub fn moveOf(action: core.Timer.Action) ?power.Move {
    return switch (action) {
        .pause, .quit => null,
        .sleep => .sleep,
        .shut_down => .shut_down,
    };
}

fn send(t: *Timer, order: power.Order) void {
    const computer = t.computer orelse return;
    const slot = t.requests.getPtr(order);
    if (slot.* != null) return t.tellUnsent(order, "What it was told the last time is still going on.");
    slot.* = power.Request.create(t.gpa, t.io, computer.obey, order, computer.heard) catch |e| {
        std.log.warn("power: {t}", .{e});
        return t.tellUnsent(order, "Zeno couldn't ask it to.");
    };
}

fn tellUnsent(t: *Timer, order: power.Order, detail: []const u8) void {
    switch (order) {
        .go => |move| t.tellRefusal(move, detail),
        .run => |own| t.tellRefusal(own.move, detail),
        .ask, .warn => {},
    }
}

/// Takes the answers that have come.
pub fn hear(t: *Timer) void {
    for (&t.requests.values) |*slot| {
        const request = slot.* orelse continue;
        if (!request.finished.load(.acquire)) continue;
        slot.* = null;
        defer request.destroy();
        switch (request.order) {
            .ask => |move| t.heard = .{ .move = move, .answer = request.answer, .at = system.clock.now(t.io) },
            .go => |move| if (request.answer != .yes) {
                var buf: [160]u8 = undefined;
                t.tellRefusal(move, why(&buf, move, request.answer));
            },
            .run => |own| if (request.answer != .yes) t.tellRefusal(own.move, "The command you set for it failed."),
            .warn => {},
        }
        t.screen.redrawAll();
    }
}

fn tellRefusal(t: *Timer, move: power.Move, detail: []const u8) void {
    // It stays: whoever set the timer may be asleep.
    t.notices.warnUntilSeen(switch (move) {
        .sleep => "The computer couldn't go to sleep",
        .shut_down => "The computer couldn't shut down",
    }, detail);
}

/// Why the computer wouldn't do what is planned, were it time now; null when
/// it would, and before that is known. To be asked again while it matters.
pub fn obstacle(t: *Timer, buf: []u8) ?[]const u8 {
    const planned = if (t.running) |*timer| timer.plan else t.plan();
    const move = moveOf(planned.action) orelse return null;
    // Nobody can say what that one would do.
    if (!isBlank(t.command(move))) return null;
    const heard = t.heard;
    if (heard == null or heard.?.move != move or system.clock.now(t.io) - heard.?.at > fresh) t.send(.{ .ask = move });
    const last = heard orelse return null;
    return if (last.move != move or last.answer == .yes) null else why(buf, move, last.answer);
}

fn why(buf: []u8, move: power.Move, answer: power.Answer) []const u8 {
    return switch (answer) {
        .yes => "",
        .held => |name| switch (move) {
            .sleep => std.fmt.bufPrint(buf, "{s} is keeping it awake.", .{name.slice()}),
            .shut_down => std.fmt.bufPrint(buf, "{s} is keeping it from shutting down.", .{name.slice()}),
        } catch "Another program is keeping it on.",
        .no => switch (move) {
            .sleep => "It can't sleep, or doesn't let Zeno put it to sleep.",
            .shut_down => "It doesn't let Zeno shut it down.",
        },
    };
}

const std = @import("std");
const app = @import("zeno-app");
const core = @import("zeno-core");
const system = @import("zeno-system");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");

const power = system.power;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

/// Stands in for the computer: it writes down what it is told, and does
/// nothing.
const Computer = struct {
    var told: [8]power.Order = undefined;
    var count: std.atomic.Value(usize) = .init(0);
    var heard: std.atomic.Value(usize) = .init(0);
    var answer: power.Answer = .yes;
    var busy: std.atomic.Value(bool) = .init(false);

    fn plugIn(f: *Fixture) void {
        count.store(0, .monotonic);
        heard.store(0, .monotonic);
        answer = .yes;
        f.state.timer.computer = .{ .obey = obey, .heard = .of(&heard, ring) };
    }

    fn obey(_: std.Io, order: power.Order) power.Answer {
        told[count.load(.monotonic)] = order;
        _ = count.fetchAdd(1, .release);
        while (busy.load(.acquire)) std.testing.io.sleep(.fromMilliseconds(2), .awake) catch break;
        return if (order == .warn) .yes else answer;
    }

    fn ring(n: *std.atomic.Value(usize)) void {
        _ = n.fetchAdd(1, .release);
    }

    /// Waits for `n` orders to have been answered, and lets the app hear.
    fn expectOrders(f: *Fixture, n: usize) ![]const power.Order {
        for (0..2000) |_| {
            if (heard.load(.acquire) >= n) break;
            try std.testing.io.sleep(.fromMilliseconds(5), .awake);
        }
        f.state.timer.hear();
        try expectEqual(n, count.load(.acquire));
        return told[0..n];
    }
};

/// Lets so many seconds go by for the timer, which looks every few of them.
fn pass(f: *Fixture, seconds: f64) void {
    var left = seconds;
    while (left > 0) : (left -= 10) {
        const running = f.state.timer.running orelse return;
        f.state.timer.look(running.looked + @min(10, left));
    }
}

fn paused(f: *Fixture) bool {
    return f.player.paused;
}

fn atEnd(f: *Fixture) bool {
    return f.player.ended;
}

fn begin(f: *Fixture, plan: core.Timer.Plan) void {
    f.state.timer.setPlan(plan);
    f.state.timer.start();
}

test "a timer is set in the settings, counts down on the bar, and pauses" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.t.typeText("b");
    try expectEqual(.timer, f.state.settings_window.section());
    f.settings.settle(0.3);
    try f.shootSettings("timer");
    try f.settings.clickText("Start timer");
    f.settings.settle(0.3);
    try expect(f.settings.hasText("Pausing in 30 min"));
    try f.shootSettings("timer-running");
    f.t.moveTo(500, 300);
    f.t.settle(0.3);
    try expect(f.t.hasText("30 min"));
    try f.shoot("timer-bar");

    pass(&f, 29 * 60);
    f.t.settle(0.5);
    try expect(f.t.hasText("Pausing in 60 s"));
    pass(&f, 30);
    f.t.settle(0.5);
    try expect(f.t.hasText("Pausing in 30 s"));
    try f.expectOption("volume-gain", "-20.000000");
    try f.shoot("timer-last-call");

    pass(&f, 30);
    try expectEqual(null, f.state.timer.running);
    try f.wait(paused);
    try f.expectOption("volume-gain", "0.000000");
    try expectEqual(100, f.player.volume);
    f.t.settle(0.5);
    try expect(!f.t.hasText("Cancel"));
}

test "the last minute can be put off or cancelled, also while locked" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    begin(&f, .{ .minutes = 5 });
    app.Command.lock.run(&f.state);
    pass(&f, 270);
    f.t.settle(0.5);
    try f.t.clickText("10 more minutes");
    f.t.settle(0.5);
    try expect(!f.t.hasText("Cancel"));
    try f.expectOption("volume-gain", "0.000000");

    pass(&f, 600);
    f.t.settle(0.5);
    try f.t.clickText("Cancel");
    try expectEqual(null, f.state.timer.running);
    pass(&f, 600);
    try f.expectOption("pause", "no");
    try expect(f.state.overlay.locked);
}

test "a timer for this file stops before the next, and one for the playlist after the last" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{ Fixture.clip, Fixture.clip }, .replace);
    try f.wait(Fixture.opened);
    begin(&f, .{ .when = .file });
    f.t.settle(0.3);
    f.player.setSpeed(.fastest);
    try f.wait(atEnd);
    try expectEqual(0, f.state.queue.playlist.current);
    try expectEqual(null, f.state.timer.running);

    begin(&f, .{ .when = .playlist, .action = .quit });
    f.state.queue.play(0);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.state.queue.playlist.current == 1 and x.player.ended;
        }
    }.done);
    try expect(f.state.timer.running.?.isLastCall());
    f.t.settle(0.5);
    try expect(f.t.containsText("Closing Zeno in "));

    pass(&f, 30);
    try std.testing.expect(f.player.gain < 0);

    // Whoever plays on isn't thrown out, and hears the film as loud as before.
    f.player.setPaused(false);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.open and !x.player.paused and !x.player.ended;
        }
    }.done);
    pass(&f, 5);
    try expect(!f.state.timer.running.?.isLastCall());
    try f.expectOption("volume-gain", "0.000000");
    try expect(!f.state.timer.warned);
}

test "a last file that can't be played ends the playlist too" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    begin(&f, .{ .when = .playlist, .action = .shut_down });
    f.state.queue.open(&.{ "/nowhere/a.mkv", "/nowhere/b.mkv" }, .replace);
    try f.state.queue.playlist.append(&.{"/nowhere/a.mkv"});
    f.state.queue.play(0);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.state.timer.running.?.isLastCall();
        }
    }.done);
}

test "the computer is warned about, saved for, and only then shut down" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    const home = try folder.home();
    try f.initAt(1180, 700, home);
    defer f.deinit();
    Computer.plugIn(&f);
    f.state.queue.open(&.{Fixture.long}, .replace);
    try f.wait(Fixture.playing);
    f.state.playback.goTo(90);
    begin(&f, .{ .minutes = 5, .action = .shut_down });
    pass(&f, 240);
    const warned = try Computer.expectOrders(&f, 1);
    try std.testing.expectEqualStrings("The computer shuts down in a minute", warned[0].warn.title);
    pass(&f, 50);
    _ = try Computer.expectOrders(&f, 1);

    pass(&f, 10);
    const orders = try Computer.expectOrders(&f, 2);
    try expectEqual(power.Move.shut_down, orders[1].go);
    try expect(f.state.memory.position(f.state.playback.file.?) >= 90);
    try expectEqual(null, f.state.timer.running);
}

test "what keeps the computer awake is said when the timer is set, and when it fails" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    Computer.plugIn(&f);
    Computer.answer = .{ .held = .init("Coffee") };
    f.state.settings_window.show(.timer);
    f.settings.settle(0.3);
    try expectEqual(0, Computer.count.load(.monotonic));
    try f.pickInSettings("Pause", "Sleep");
    const asked = try Computer.expectOrders(&f, 1);
    try expectEqual(power.Move.sleep, asked[0].ask);
    f.settings.frame();
    try expect(f.settings.containsText("Coffee is keeping it awake."));
    try f.shootSettings("timer-held");

    begin(&f, .{ .minutes = 5, .action = .sleep });
    pass(&f, 240);
    _ = try Computer.expectOrders(&f, 2);
    pass(&f, 60);
    const orders = try Computer.expectOrders(&f, 3);
    try expectEqual(power.Move.sleep, orders[2].go);
    f.t.settle(20);
    try expect(f.t.hasText("The computer couldn't go to sleep"));
    try f.shoot("timer-refused");
}

test "a command of one's own is typed in the settings and run in place of asking" {
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    const home = try folder.home();
    try f.initAt(1180, 700, home);
    defer f.deinit();
    Computer.plugIn(&f);
    f.state.settings_window.show(.timer);
    f.settings.settle(0.3);
    try f.pickInSettings("Pause", "Sleep");
    try f.settings.clickText("Leave empty to ask the system");
    f.settings.settle(0.3);
    // Letters and keys that are shortcuts elsewhere.
    f.settings.typeText("b q 5");
    try expect(f.state.settings_window.open and !f.screen.without_window.closed);
    f.settings.settle(0.3);
    try expect(f.settings.hasText("b q 5"));
    try f.shootSettings("timer-command");
    // The first Escape leaves the field, the next one the window.
    f.settings.key(.escape);
    try expect(f.state.settings_window.open);
    f.settings.key(.escape);
    try expect(!f.state.settings_window.open);

    const before = Computer.count.load(.monotonic);
    begin(&f, .{ .minutes = 5, .action = .sleep });
    pass(&f, 240);
    _ = try Computer.expectOrders(&f, before + 1);
    pass(&f, 60);
    const orders = try Computer.expectOrders(&f, before + 2);
    try std.testing.expectEqualStrings("b q 5", orders[before + 1].run.command.slice());

    // Kept, and running is not.
    const saved = system.settings.load(std.testing.io, folder.arena.allocator(), home).settings;
    try std.testing.expectEqualStrings("b q 5", saved.sleep_command.slice());
    try std.testing.expectEqualStrings("", saved.shut_down_command.slice());
    try expectEqual(.sleep, saved.timer.action);
}

test "a timer that finds the last command still running says so" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    Computer.plugIn(&f);
    f.state.memory.settings.sleep_command = .init("wait-for-ever");
    Computer.busy.store(true, .release);
    defer Computer.busy.store(false, .release);
    f.state.timer.setPlan(.{ .action = .sleep });
    for (0..2) |_| {
        f.state.timer.start();
        f.state.timer.running.?.due = f.state.timer.running.?.looked + 1;
        pass(&f, 1);
    }
    f.t.settle(0.5);
    try expect(f.t.hasText("The computer couldn't go to sleep"));
    Computer.busy.store(false, .release);
    _ = try Computer.expectOrders(&f, 1);
}

test "a command longer than fits is not cut short" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const typed = f.state.timer.typed.getPtr(.shut_down);
    typed.set("poweroff");
    f.state.timer.commandTyped(.shut_down);
    typed.set(&@as([300]u8, @splat('x')));
    f.state.timer.commandTyped(.shut_down);
    try std.testing.expectEqualStrings("poweroff", typed.text());
}

test "a computer that slept wakes to no timer" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    Computer.plugIn(&f);
    begin(&f, .{ .minutes = 30, .action = .shut_down });
    f.state.timer.look(f.state.timer.running.?.looked + 8 * std.time.s_per_hour);
    try expectEqual(null, f.state.timer.running);
    _ = try Computer.expectOrders(&f, 0);
    f.t.settle(0.5);
    try expect(f.t.hasText("The timer was stopped"));
}

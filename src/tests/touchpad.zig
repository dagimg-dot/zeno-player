const std = @import("std");
const nanoui = @import("nanoui");
const Fixture = @import("Fixture.zig");
const controls_bar = @import("zeno-views").controls_bar;
const expect = std.testing.expect;
const expectApprox = std.testing.expectApproxEqAbs;

const window: nanoui.ui.Rect = .{ .w = 1180, .h = 700 };

fn start(f: *Fixture) !void {
    try f.init(window.w, window.h);
    errdefer f.deinit();
    try f.watch();
    f.state.queue.open(&.{Fixture.long}, .replace);
    // One to go on to.
    f.state.queue.open(&.{Fixture.clip}, .add);
    try f.wait(Fixture.playing);
    f.state.queue.togglePause();
    f.state.playback.goTo(30);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            var seeking: [8]u8 = undefined;
            return x.player.paused and @abs(x.player.time - 30) < 0.01 and
                std.mem.eql(u8, x.player.client.text("seeking", &seeking), "no");
        }
    }.done);
    f.t.moveTo(500, 300);
    f.t.settle(0.3);
}

/// Two fingers go so many points in each frame, and stay on the touchpad.
fn slide(f: *Fixture, right: f32, up: f32, frames: usize) !void {
    for (0..frames) |i| {
        const in = &f.t.ctx.input;
        in.scroll = .{ .x = right, .y = -up };
        in.scroll_inverted = true;
        in.scroll_phase = if (f.state.overlay.swipe == null and i == 0) .began else .changed;
        f.t.frame();
        f.player.drain();
        try std.testing.io.sleep(.fromMilliseconds(2), .awake);
    }
}

fn lift(f: *Fixture) void {
    f.t.ctx.input.scroll_phase = .ended;
    f.t.frame();
}

test "two fingers sideways go through the file, and say how far" {
    var f: Fixture = undefined;
    try start(&f);
    defer f.deinit();
    const volume = f.player.volume;
    // Slowly, and not quite straight.
    try slide(&f, 2, 0.5, 104);
    const at = f.state.overlay.seeking.? * f.player.duration;
    try expectApprox(36, at, 0.5);
    f.t.settle(0.05);
    try expect(f.t.hasText("0:36"));
    try expect(std.mem.endsWith(u8, f.state.notices.message.slice(), "+0:06"));
    try f.shoot("swipe");
    lift(&f);
    try expect(f.state.overlay.seeking == null);
    try expectApprox(at, f.player.time, 0.01);
    try std.testing.expectEqual(volume, f.player.volume);

    try slide(&f, -2, 0, 54);
    lift(&f);
    try expect(f.player.time < at);
    try expect(std.mem.indexOf(u8, f.state.notices.message.slice(), "-0:0") != null);
}

test "fingers that rest show the very picture, and go on from it" {
    var f: Fixture = undefined;
    try start(&f);
    defer f.deinit();
    try slide(&f, 2, 0, 50);
    const at = f.state.overlay.seeking.? * f.player.duration;
    f.t.advance(0.3);
    try expect(f.state.overlay.seeking == null);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time > 30.5 and x.player.time < 40;
        }
    }.done);
    try expectApprox(at, f.player.time, 0.05);
    // The same two fingers, further.
    try slide(&f, 2, 0, 50);
    try expect(f.state.overlay.seeking.? * f.player.duration > at + 1);
    // However long they rest, and wherever they then go first, they keep to it.
    f.t.advance(3);
    const volume = f.player.volume;
    const rested = f.player.time;
    try slide(&f, 0, -7, 20);
    try slide(&f, 2, 0, 50);
    try expect(f.state.overlay.seeking.? * f.player.duration > rested + 1);
    lift(&f);
    try std.testing.expectEqual(volume, f.player.volume);
}

test "two fingers up are louder and down quieter, however slowly" {
    var f: Fixture = undefined;
    try start(&f);
    defer f.deinit();
    f.state.playback.setVolume(50);
    try f.expectOption("volume", "50.000000");
    // A third of a percent in a frame, which mpv is told and tells back.
    try slide(&f, 0, 2, 74);
    try expectApprox(70, f.player.volume, 1);
    lift(&f);
    try slide(&f, 1, -2, 39);
    lift(&f);
    try expectApprox(60, f.player.volume, 1);
    try expectApprox(30, f.player.time, 0.01);

    // Beyond the loudest it stays there, and comes back at once.
    try slide(&f, 0, 40, 30);
    try std.testing.expectEqual(100, f.player.volume);
    try slide(&f, 0, -7, 10);
    try expectApprox(90, f.player.volume, 0.5);
    lift(&f);
}

test "over the seek bar and the volume, both ways move what is under the pointer" {
    var f: Fixture = undefined;
    try start(&f);
    defer f.deinit();
    f.state.playback.setVolume(50);
    const bar = controls_bar.place(window);
    f.t.moveTo(bar.x + bar.w / 2, bar.y + 10 + 9);
    f.t.settle(0.3);
    try slide(&f, 0, 2, 40);
    try expect(f.state.overlay.seeking.? * f.player.duration > 31);
    lift(&f);
    try std.testing.expectEqual(50, f.player.volume);

    const time = f.player.time;
    const slider = for (f.t.ctx.nodes.items) |n| {
        if (n.rect.w == 84 and n.rect.h == 24) break n.rect;
    } else return error.NoVolume;
    f.t.moveTo(slider.x + 10, slider.y + 12);
    f.t.settle(0.3);
    try slide(&f, 7, 0, 12);
    lift(&f);
    try expectApprox(60, f.player.volume, 1);
    try std.testing.expectEqual(time, f.player.time);
}

test "going too far stops short of the end, and never opens the next file" {
    var f: Fixture = undefined;
    try start(&f);
    defer f.deinit();
    const file = f.state.queue.playlist.current;
    const bar = controls_bar.place(window);
    f.t.moveTo(bar.x + bar.w / 2, bar.y + 10 + 9);
    f.t.settle(0.3);
    try slide(&f, 60, 0, 60);
    lift(&f);
    try expectApprox(f.player.duration - 1, f.player.time, 0.01);
    try std.testing.expectEqual(file, f.state.queue.playlist.current);
    try slide(&f, -60, 0, 60);
    lift(&f);
    try std.testing.expectEqual(0, f.player.time);
}

test "in the last second fingers forward stay there, and back go back" {
    var f: Fixture = undefined;
    try start(&f);
    defer f.deinit();
    const late = f.player.duration - 0.4;
    f.state.playback.goTo(late);
    f.t.settle(0.2);
    try slide(&f, 3, 0, 20);
    lift(&f);
    try expectApprox(late, f.player.time, 0.01);
    try slide(&f, -3, 0, 30);
    lift(&f);
    try expect(f.player.time < late - 1);
}

test "fingers from the file before leave the next one where it is" {
    var f: Fixture = undefined;
    try start(&f);
    defer f.deinit();
    const file = f.state.queue.playlist.current.?;
    try slide(&f, 4, 0, 20);
    f.t.typeText("n");
    try f.wait(Fixture.playing);
    try std.testing.expectEqual(file + 1, f.state.queue.playlist.current.?);
    try slide(&f, 20, 0, 20);
    try expect(f.state.overlay.seeking == null);
    try expect(f.player.time < 5);
    lift(&f);
    // Touching anew, they are for this one.
    try slide(&f, 2, 0, 20);
    try expect(f.state.overlay.seeking != null);
    lift(&f);
}

test "fingers do nothing while the controls are locked, or a menu is open" {
    var f: Fixture = undefined;
    try start(&f);
    defer f.deinit();
    const volume = f.player.volume;
    for ([_][2]f32{ .{ 20, 0 }, .{ 0, -20 } }) |way| {
        f.state.overlay.lock();
        try slide(&f, way[0], way[1], 10);
        lift(&f);
        f.state.overlay.locked = false;
        f.state.overlay.openContextMenu(.{ .x = 100, .y = 40 });
        f.t.settle(0.3);
        try slide(&f, way[0], way[1], 10);
        lift(&f);
        f.state.overlay.context_menu = false;
    }
    try expectApprox(30, f.player.time, 0.01);
    try std.testing.expectEqual(volume, f.player.volume);
}

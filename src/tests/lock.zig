const std = @import("std");
const app = @import("zeno-app");
const Fixture = @import("Fixture.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

/// Paused, with the playlist open: things that locking has to put away.
fn start(f: *Fixture) !void {
    try f.init(1180, 700);
    errdefer f.deinit();
    f.state.queue.open(&.{ Fixture.clip, Fixture.long }, .replace);
    try f.wait(Fixture.opened);
    f.state.queue.togglePause();
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.paused;
        }
    }.done);
    f.t.typeText("l");
    f.t.settle(1);
}

test "locked, no key, click or wheel changes anything" {
    var f: Fixture = undefined;
    try start(&f);
    defer f.deinit();
    f.typeShifted("L");
    f.t.settle(1);
    try expect(f.state.overlay.locked);
    try expectEqual(null, f.state.overlay.panel);

    const at = f.state.queue.playlist.current;
    const volume = f.state.memory.settings.volume;
    for (std.enums.values(app.Command)) |command| if (command != .lock) command.run(&f.state);
    f.t.typeText(" nxlm5<?");
    f.t.key(.down);
    f.t.key(.right);
    f.t.key(.escape);
    f.t.click(300, 300);
    f.t.click(300, 300);
    f.t.scroll(300, 300, 3);
    f.t.drop(300, 300, &.{"file:///nowhere/other.mkv"}, "");
    try std.testing.io.sleep(.fromMilliseconds(100), .awake);
    f.player.drain();
    f.t.settle(1);
    try expect(f.player.paused);
    try expect(!f.player.muted);
    try expect(!f.state.overlay.closing);
    try expect(!f.screen.isFullScreen());
    try expect(!f.state.overlay.menuOpen());
    try expectEqual(null, f.state.overlay.panel);
    try expectEqual(at, f.state.queue.playlist.current);
    try expectEqual(2, f.state.queue.playlist.paths.items.len);
    try expectEqual(volume, f.state.memory.settings.volume);
    try expect(f.player.speed.isUsual());

    f.typeShifted("L");
    f.t.typeText("m");
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.muted;
        }
    }.done);
}

test "locked, the way out comes up under the pointer, and goes away by itself" {
    var f: Fixture = undefined;
    try start(&f);
    defer f.deinit();
    f.t.moveTo(590, 200);
    app.Command.lock.run(&f.state);
    f.t.settle(0.5);
    try expect(f.t.containsText("Locked. Shift L unlocks"));
    try expect(!f.t.containsText("Unlock"));
    try expect(!f.t.containsText("/ 0:"));

    // Neither a key nor a move elsewhere brings it.
    f.t.typeText("x");
    f.t.moveTo(300, 300);
    f.t.settle(1);
    try expect(!f.t.containsText("Unlock"));

    f.t.moveTo(400, 620);
    f.t.settle(1);
    try expect(f.t.containsText("Unlock"));
    try f.shoot("locked");
    f.state.activity.moved_at -= 10;
    f.t.settle(1);
    try expect(!f.t.containsText("Unlock"));

    f.t.moveTo(590, 640);
    f.t.settle(1);
    try f.t.clickText("Unlock");
    f.t.settle(1);
    try expect(!f.state.overlay.locked);
    try expect(f.player.paused);
    try expect(f.t.containsText("/ 0:"));
}

test "a lock lasts into the next file, and never outlives the last" {
    var f: Fixture = undefined;
    try start(&f);
    defer f.deinit();
    app.Command.lock.run(&f.state);
    f.state.queue.next();
    try f.wait(Fixture.playing);
    try expect(f.state.overlay.locked);
    f.player.open = false;
    f.t.settle(0.5);
    try expect(!f.state.overlay.locked);
    try expect(f.t.containsText("Continue"));
}

const std = @import("std");
const Fixture = @import("Fixture.zig");
const expect = std.testing.expect;

test "the logo opens on the start screen and then rests" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.t.advance(0.3);
    try f.shoot("logo-opening");
    f.t.advance(1.5);
    try f.shoot("logo");
    try expect(hasLogo(&f));
    const frames = f.state.frames;
    f.t.settle(1);
    try expect(f.state.frames - frames <= 2);
}

test "a file that is slow to open shows that something happens, a quick one doesn't" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    // Not told of mpv's news, the app doesn't know that the file is open.
    f.state.queue.open(&.{Fixture.clip}, .replace);
    f.t.advance(0.3);
    try expect(!hasLogo(&f));
    f.t.advance(1.2);
    try expect(hasLogo(&f));
    try f.shoot("loading");

    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return !x.player.loading;
        }
    }.done);
    try expect(!hasLogo(&f));
}

test "without video the window says why, and the file plays on" {
    for (std.enums.values(@import("zeno-screen").Trouble)) |trouble| {
        var f: Fixture = undefined;
        try f.init(480, 270);
        defer f.deinit();
        f.screen.trouble = trouble;
        f.t.settle(0.5);
        try expect(!f.t.containsText("The sound still plays."));
        f.state.queue.open(&.{Fixture.clip}, .replace);
        try f.wait(Fixture.opened);
        try expect(f.t.containsText("The sound still plays."));
        try expect(f.t.containsText("Zeno can't show video"));
        try f.shoot(@tagName(trouble));
    }
}

fn hasLogo(f: *Fixture) bool {
    return for (f.t.ctx.nodes.items) |n| {
        if (n.content == .canvas) break true;
    } else false;
}

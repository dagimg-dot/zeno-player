const std = @import("std");
const app = @import("zeno-app");
const FilmServer = @import("FilmServer.zig");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// A song on the web that calls itself Tizita.
const Web = struct {
    server: FilmServer,
    arena: std.heap.ArenaAllocator,

    fn init(w: *Web) !void {
        w.arena = .init(std.testing.allocator);
        errdefer w.arena.deinit();
        const song = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, Fixture.song, w.arena.allocator(), .limited(1 << 20));
        try w.server.init(song, 0);
    }

    fn deinit(w: *Web) void {
        w.server.deinit();
        w.arena.deinit();
    }

    /// It gives the song whatever is asked for.
    fn link(w: *Web, name: []const u8) ![]const u8 {
        return std.fmt.allocPrint(w.arena.allocator(), "http://127.0.0.1:{d}/{s}", .{ w.server.listener.socket.address.getPort(), name });
    }
};

const ctrl_v: @import("nanoui").ui.Shortcut = .{ .key = 'v', .ctrl = true };

fn isNamed(f: *Fixture) bool {
    return Fixture.playing(f) and std.mem.eql(u8, f.state.queue.title(), "Tizita");
}

test "Ctrl V plays the link that was copied, by the name it gives itself" {
    var web: Web = undefined;
    try web.init();
    defer web.deinit();
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.screen.without_window.copied = try std.fmt.allocPrint(web.arena.allocator(), "  {s}\r\n", .{try web.link("watch?v=1")});
    try expect(f.t.shortcut(ctrl_v));
    try f.wait(isNamed);
    try expectEqual(1, f.state.queue.playlist.paths.items.len);
    try expect(f.t.hasText("Tizita"));
    try expectEqualStrings("Tizita", app.desktop.facts(&f.state).title.slice());

    f.state.overlay.togglePlaylist();
    f.t.settle(0.5);
    try f.shoot("link");
}

test "links dropped from a browser play in their order, called as they are written" {
    var web: Web = undefined;
    try web.init();
    defer web.deinit();
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.t.drop(300, 300, &.{ try web.link("The%20General%20(1926).mp3?key=1"), "javascript:alert(1)", try web.link("watch?v=2") }, "");
    try f.wait(Fixture.playing);
    try expectEqual(2, f.state.queue.playlist.paths.items.len);
    // Files beside it are called by their names too, not by what is in them.
    try expectEqualStrings("The General (1926)", f.state.queue.title());

    f.state.overlay.togglePlaylist();
    f.t.settle(0.5);
    f.t.drop(1000, 400, &.{try web.link("More.mp3")}, "");
    f.t.settle(0.3);
    try expectEqual(3, f.state.queue.playlist.paths.items.len);
    try expect(f.t.hasText("More"));
}

test "what is copied and leads nowhere opens nothing" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    for ([_][]const u8{ "", "a few words, and no link", "edl:///etc/passwd", "://" }) |text| {
        f.screen.without_window.copied = text;
        f.state.notices.say("", .{});
        try expect(f.t.shortcut(ctrl_v));
        f.t.settle(0.3);
        try expect(f.t.hasText("No link is copied"));
        try expectEqualStrings("clip", f.state.queue.title());
    }
}

test "the menu opens a copied link while the playlist it replaces is shown" {
    var web: Web = undefined;
    try web.init();
    defer web.deinit();
    var folder: Folder = .init();
    defer folder.deinit();
    const links = try folder.links(&.{ "One.mkv", "Two.mkv" });
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.openLinks(links, .replace);
    try f.wait(Fixture.opened);
    f.state.overlay.playlist = true;
    f.state.overlay.openContextMenu(.{ .x = 200, .y = 60 });
    f.t.settle(0.5);
    try f.shoot("link-menu");
    f.screen.without_window.copied = try web.link("watch?v=1");
    try f.t.clickText("Open copied link");
    try f.wait(isNamed);
    try expect(!f.t.hasText("Two"));
}

test "Ctrl V in a field is the field's" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.settings_window.show(.subtitles);
    f.settings.settle(0.3);
    try expect(f.settings.shortcut(.{ .key = 'f', .cmd = true }));
    f.settings.settle(0.3);
    try expect(!f.settings.shortcut(ctrl_v));
    try expect(!f.state.queue.opening_copied);
    f.pressInSettings(.escape);
    f.settings.settle(0.3);
    try expect(f.settings.shortcut(ctrl_v));
    try expect(f.state.queue.opening_copied);
}

test "a link is still called by its name when Zeno opens again, and in a saved playlist" {
    var web: Web = undefined;
    try web.init();
    defer web.deinit();
    var folder: Folder = .init();
    defer folder.deinit();
    const list = try folder.path("list.m3u");
    var f: Fixture = undefined;
    {
        try f.initAt(1180, 700, try folder.home());
        defer f.deinit();
        f.state.queue.open(&.{try web.link("watch?v=1")}, .replace);
        try f.wait(isNamed);
        f.state.queue.save(list);
        f.state.close();
    }
    {
        try f.initAt(1180, 700, try folder.home());
        defer f.deinit();
        f.state.queue.restore();
        f.t.settle(0.3);
        try expect(f.t.hasText("Tizita"));
    }
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{list}, .replace);
    try expectEqualStrings("Tizita", f.state.queue.title());
}

test "a page that can't be played says what it takes" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    // Nobody listens there.
    f.state.queue.open(&.{"http://127.0.0.1:1/watch?v=1"}, .replace);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.state.notices.warnings.items.len > 0;
        }
    }.done);
    try f.shoot("link-failed");
    const warning = f.state.notices.warnings.items[0];
    try expectEqualStrings("Couldn't play 127.0.0.1:1/watch?v=1", warning.title);
    try expect(std.mem.indexOf(u8, warning.detail, "yt-dlp") != null);
}

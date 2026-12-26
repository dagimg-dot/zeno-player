const std = @import("std");
const FilmServer = @import("FilmServer.zig");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const expect = std.testing.expect;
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

fn isNamed(f: *Fixture) bool {
    return Fixture.playing(f) and std.mem.eql(u8, f.state.queue.title(), "Tizita");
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

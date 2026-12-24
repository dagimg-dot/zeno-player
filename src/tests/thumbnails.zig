const std = @import("std");
const nanoui = @import("nanoui");
const Thumbnails = @import("zeno-player").Thumbnails;
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

/// Shows these in frame after frame until it is known what each looks like.
fn show(t: *Thumbnails, paths: []const []const u8) !void {
    const until = Fixture.now() + 15;
    while (Fixture.now() < until) {
        t.begin();
        var coming: usize = 0;
        for (paths) |path| coming += @intFromBool(t.of(path) == .coming);
        t.finish();
        if (coming == 0) return;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.NoThumbnails;
}

test "each video has its own picture, and what has none is not waited for" {
    var folder: Folder = .init();
    defer folder.deinit();
    const song = try folder.copy(Fixture.song, "a song by its sound.mkv");
    const broken = try folder.path("broken.mkv");
    try folder.tmp.dir.writeFile(std.testing.io, .{ .sub_path = "broken.mkv", .data = "not a video" });
    var t: Thumbnails = .init(std.testing.allocator, std.testing.io);
    defer t.deinit();

    const before = Fixture.now();
    try show(&t, &.{ broken, song, "/no/such.mkv", Fixture.song, "https://example.com/film.mkv", Fixture.clip, Fixture.long });
    try expect(Fixture.now() - before < 5);
    for ([_][]const u8{ broken, song, "/no/such.mkv", Fixture.song, "https://example.com/film.mkv" }) |path| try expect(t.of(path) == .none);

    const clip = t.of(Fixture.clip).picture;
    const long = t.of(Fixture.long).picture;
    try expect(clip.serial != long.serial);
    try expect(!std.mem.eql(u8, clip.pixels.bytes, long.pixels.bytes));
    try expectEqual(288, clip.pixels.width);
    for (std.mem.bytesAsSlice([4]u8, clip.pixels.bytes)) |pixel| try expect(pixel[3] == 255);
}

test "only the videos in sight are looked at, and the pictures kept have a limit" {
    var folder: Folder = .init();
    defer folder.deinit();
    const a = folder.arena.allocator();
    const clip = try std.fmt.allocPrint(a, "{s}/{s}", .{ try std.process.currentPathAlloc(std.testing.io, a), Fixture.clip });
    var paths: [300][]const u8 = undefined;
    for (&paths, 0..) |*path, i| {
        const name = try std.fmt.allocPrint(a, "{d}.mkv", .{i});
        try folder.tmp.dir.symLink(std.testing.io, clip, name, .{});
        path.* = try folder.path(name);
    }
    var t: Thumbnails = .init(std.testing.allocator, std.testing.io);
    defer t.deinit();

    // Passed by on the way down, too fast to be made.
    for (0..290) |i| {
        t.begin();
        for (paths[i..][0..10]) |path| _ = t.of(path);
        t.finish();
    }
    try show(&t, paths[290..]);
    try expect(t.kept.count() < 100);

    const before = Fixture.now();
    var from: usize = 150;
    while (from < paths.len) : (from += 10) try show(&t, paths[from..][0..10]);
    // A fifth of a second for each, if mpv were left waiting.
    try expect(Fixture.now() - before < 10);
    try expectEqual(120, t.kept.count());
    t.begin();
    try expect(t.of(paths[299]) == .picture);
    try expect(t.of(paths[155]) == .coming);
    t.finish();
}

test "a long list of files that are gone holds nothing up" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var paths: [300][]const u8 = undefined;
    for (&paths, 0..) |*path, i| path.* = try std.fmt.allocPrint(arena.allocator(), "/no/{d}.mkv", .{i});
    var t: Thumbnails = .init(std.testing.allocator, std.testing.io);
    defer t.deinit();
    const before = Fixture.now();
    var from: usize = 0;
    while (from < paths.len) : (from += 10) try show(&t, paths[from..][0..10]);
    try expect(Fixture.now() - before < 5);
}

test "Zeno can be closed while pictures are being made" {
    for (0..4) |i| {
        var t: Thumbnails = .init(std.testing.allocator, std.testing.io);
        defer t.deinit();
        t.begin();
        for ([_][]const u8{ Fixture.clip, Fixture.long }) |path| _ = t.of(path);
        t.finish();
        try std.testing.io.sleep(.fromMilliseconds(@intCast(i * 15)), .awake);
    }
}

fn pictures(f: *Fixture) usize {
    var n: usize = 0;
    for (f.t.ctx.nodes.items) |node| n += @intFromBool(node.content == .image and node.rect.w == 72);
    return n;
}

fn first(f: *Fixture) ?nanoui.ui.Rect {
    for (f.t.ctx.nodes.items) |node| if (node.content == .image and node.rect.w == 72) return node.rect;
    return null;
}

/// The line there that has these words, as it is drawn.
fn inPanel(f: *Fixture, words: []const u8) ?nanoui.ui.Rect {
    for (f.t.ctx.nodes.items) |node| switch (node.content) {
        .text => |text| if (node.rect.x > 1180 - 340 and std.mem.find(u8, text.str, words) != null) return node.rect,
        else => {},
    };
    return null;
}

fn four(f: *Fixture) bool {
    f.t.settle(0.05);
    return pictures(f) == 4;
}

test "the playlist shows a picture of each video, and an icon for a song" {
    var folder: Folder = .init();
    defer folder.deinit();
    const paths = [_][]const u8{
        try folder.copy(Fixture.clip, "Birch Wood.mkv"),
        try folder.copy(Fixture.long, "Grey Harbour, a film with a name that takes both of its lines and then more, part 2.mkv"),
        try folder.copy(Fixture.song, "Old Song.mp3"),
        try folder.copy(Fixture.long, "ፊልም.mkv"),
        try folder.copy(Fixture.clip, "Winter Pass.mkv"),
        "/no/such/film.mkv",
    };
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&paths, .replace);
    try f.state.queue.playlist.append(paths[5..]);
    try f.wait(Fixture.opened);
    try expectEqual(0, pictures(&f));
    f.state.overlay.togglePlaylist();
    f.t.settle(0.5);
    try f.wait(four);
    try f.shoot("thumbnails");

    // A name of one line is as high as the middle of its picture.
    const short = inPanel(&f, "Birch Wood").?;
    const picture = first(&f).?;
    try expect(@abs(short.y + short.h / 2 - picture.y - picture.h / 2) < 1.5);
    try expect(inPanel(&f, "Grey Harbour,").?.y < inPanel(&f, "part 2").?.y);

    try expect(inPanel(&f, "ፊልም") != null);

    // The picture plays its file as the name does.
    const last = inPanel(&f, "Winter Pass").?;
    f.t.click(picture.x + 20, last.y + last.h / 2);
    try std.testing.expectEqualStrings("Winter Pass", f.state.queue.title());
}

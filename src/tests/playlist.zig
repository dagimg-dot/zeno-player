const std = @import("std");
const nanoui = @import("nanoui");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "videos dropped on the window play sorted, and the panel lists them" {
    var folder: Folder = .init();
    defer folder.deinit();
    const links = try folder.links(&.{ "Show E10.mkv", "Show E2.mkv", "Show E1.mkv" });
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try expect(f.t.hasText("Drop videos, folders or links here"));

    f.t.drop(300, 300, links, "");
    try f.wait(Fixture.opened);
    try expectEqual(3, f.state.queue.playlist.paths.items.len);
    try expectEqual(0, f.state.queue.playlist.current.?);
    try std.testing.expectEqualStrings("Show E1", f.state.queue.title());

    f.state.overlay.togglePlaylist();
    f.t.settle(0.5);
    try f.shoot("playlist");
    const first = f.t.findText("Show E2").?;
    const last = f.t.findText("Show E10").?;
    try expect(first.y < last.y and first.x > 1180 - 340);

    try f.t.clickText("Show E10");
    try expectEqual(2, f.state.queue.playlist.current.?);
}

test "a long name is cut to fit the controls and the panel" {
    var folder: Folder = .init();
    defer folder.deinit();
    const long = "A very long name of a video that goes on and on, 2024, 2160p, with everything in it and then some more";
    const links = try folder.links(&.{ long ++ ".mkv", "short.mkv" });
    var f: Fixture = undefined;
    try f.init(1100, 700);
    defer f.deinit();
    f.state.queue.openLinks(links, .replace);
    try f.wait(Fixture.opened);
    f.state.overlay.togglePlaylist();
    f.t.settle(0.5);
    try f.shoot("long-name");
    var seen: usize = 0;
    for (f.t.ctx.nodes.items) |n| switch (n.content) {
        .text => |text| if (std.mem.startsWith(u8, text.str, "A very long")) {
            seen += 1;
            const right: f32 = if (n.rect.x < 760) 760 else 1100;
            try expect(n.rect.w > 100 and n.rect.x + n.rect.w < right - 8);
        },
        else => {},
    };
    const in_controls_message_and_panel = 3;
    try expectEqual(in_controls_message_and_panel, seen);
}

test "a drop on the panel adds to the playlist and doesn't disturb what plays" {
    var folder: Folder = .init();
    defer folder.deinit();
    var elsewhere: Folder = .init();
    defer elsewhere.deinit();
    const added = try elsewhere.links(&.{ "b.mkv", "not chosen.mkv" });
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.openLinks(try folder.links(&.{"a.mkv"}), .replace);
    try f.wait(Fixture.opened);
    f.state.overlay.togglePlaylist();
    f.t.settle(0.5);
    f.t.drop(1000, 300, added[0..1], "");
    try expectEqual(2, f.state.queue.playlist.paths.items.len);
    try expectEqual(0, f.state.queue.playlist.current.?);
}

test "a finished video goes on to the next, and the last one stays" {
    var folder: Folder = .init();
    defer folder.deinit();
    const links = try folder.links(&.{ "a.mkv", "b.mkv" });
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.openLinks(links, .replace);
    for (0..2) |i| {
        try f.wait(Fixture.opened);
        try expectEqual(i, f.state.queue.playlist.current.?);
        f.player.seekTo(9.8, .frame);
        if (i == 0) try f.wait(onSecond) else try f.wait(atEnd);
    }
    try expectEqual(1, f.state.queue.playlist.current.?);
}

fn onSecond(f: *Fixture) bool {
    return f.state.queue.playlist.current == 1;
}

fn atEnd(f: *Fixture) bool {
    return f.player.ended;
}

test "a file that can't be played is told of and passed over" {
    var folder: Folder = .init();
    defer folder.deinit();
    var links = [_][]const u8{ "", "" };
    try folder.tmp.dir.writeFile(std.testing.io, .{ .sub_path = "a broken.mkv", .data = "not a video" });
    links[1] = (try folder.links(&.{"b.mkv"}))[0];
    links[0] = try std.fmt.allocPrint(folder.arena.allocator(), "{s}a%20broken.mkv", .{links[1][0 .. links[1].len - "b.mkv".len]});
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.openLinks(&links, .replace);
    try f.wait(onSecond);
    try f.wait(Fixture.opened);
    try expect(f.t.hasText("Couldn't play a broken"));
}

test "a file taken out of the playlist is gone from the panel" {
    var folder: Folder = .init();
    defer folder.deinit();
    const links = try folder.links(&.{ "a.mkv", "b.mkv" });
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.openLinks(links, .replace);
    try f.wait(Fixture.opened);
    f.state.overlay.togglePlaylist();
    f.t.settle(0.5);
    const row = f.t.findText("b").?;
    f.t.moveTo(1140, row.y + row.h / 2);
    f.t.settle(0.2);
    f.t.click(1152, row.y + row.h / 2);
    try expectEqual(1, f.state.queue.playlist.paths.items.len);
    try expect(!f.t.hasText("b"));
}

test "one video opened brings its folder, and the panel shows where it is" {
    var folder: Folder = .init();
    defer folder.deinit();
    var names: [40][]const u8 = undefined;
    for (&names, 1..) |*name, i| name.* = try std.fmt.allocPrint(folder.arena.allocator(), "E{d}.mkv", .{i});
    const links = try folder.links(&names);
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.openLinks(links[29..30], .replace);
    try f.wait(Fixture.opened);
    try expectEqual(40, f.state.queue.playlist.paths.items.len);
    try std.testing.expectEqualStrings("E30", f.state.queue.title());

    f.state.overlay.togglePlaylist();
    f.t.settle(0.5);
    try f.shoot("folder");
    const row = f.t.findText("E31").?;
    try expect(row.y > 56 and row.y < 700);

    // A row in sight is played where it is: the list stays put.
    const next = f.t.findText("E32").?;
    try f.t.clickText("E31");
    f.t.settle(0.5);
    try expectEqual(next.y, f.t.findText("E32").?.y);
    f.state.queue.previous();
    try std.testing.expectEqualStrings("E30", f.state.queue.title());
}

test "a few videos chosen together play alone" {
    var folder: Folder = .init();
    defer folder.deinit();
    const links = try folder.links(&.{ "a.mkv", "b.mkv", "c.mkv" });
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.openLinks(links[0..2], .replace);
    try expectEqual(2, f.state.queue.playlist.paths.items.len);
}

test "a file taken out while it plays is followed by the one after it" {
    var folder: Folder = .init();
    defer folder.deinit();
    const links = try folder.links(&.{ "a.mkv", "b.mkv", "c.mkv" });
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.openLinks(links, .replace);
    f.state.queue.play(1);
    try f.wait(Fixture.opened);
    f.state.overlay.togglePlaylist();
    f.t.settle(0.5);
    const row = inPanel(&f, "b").?;
    f.t.moveTo(1140, row.y + row.h / 2);
    f.t.settle(0.2);
    f.t.click(1152, row.y + row.h / 2);
    try expectEqual(2, f.state.queue.playlist.paths.items.len);
    try expectEqual(null, f.state.queue.playlist.current);
    f.player.seekTo(9.8, .frame);
    try f.wait(onAny);
    try std.testing.expectEqualStrings("c", f.state.queue.title());
}

test "a playlist whose drive is gone is not run through to its end" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    var paths: [20][]const u8 = undefined;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    for (&paths, 0..) |*path, i| path.* = try std.fmt.allocPrint(arena.allocator(), "/no/such/drive/{d}.mkv", .{i});
    f.state.queue.open(&paths, .replace);
    try f.wait(stopped);
    for (0..20) |_| {
        f.player.drain();
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try expectEqual(2, f.state.queue.playlist.current.?);
    try expectEqual(20, f.state.queue.playlist.paths.items.len);
}

fn stopped(f: *Fixture) bool {
    return !f.player.open;
}

/// The controls name what plays too: the panel's own.
fn inPanel(f: *Fixture, name: []const u8) ?nanoui.ui.Rect {
    for (f.t.ctx.nodes.items) |n| switch (n.content) {
        .text => |text| if (n.rect.x > 1180 - 340 and std.mem.eql(u8, text.str, name)) return n.rect,
        else => {},
    };
    return null;
}

fn onAny(f: *Fixture) bool {
    return f.state.queue.playlist.current != null;
}

test "a playlist that was emptied stays empty, and one without what played goes on after it" {
    var folder: Folder = .init();
    defer folder.deinit();
    const links = try folder.links(&.{ "a.mkv", "b.mkv", "c.mkv" });
    var f: Fixture = undefined;
    {
        try f.initAt(1180, 700, try folder.home());
        defer f.deinit();
        f.state.queue.openLinks(links, .replace);
        try f.wait(Fixture.opened);
        f.state.queue.play(1);
        try f.wait(Fixture.opened);
        f.state.queue.remove(1);
        f.t.settle(0.2);
        f.state.close();
    }
    {
        try f.initAt(1180, 700, try folder.home());
        defer f.deinit();
        f.state.queue.restore();
        try std.testing.expectEqualStrings("c", f.state.queue.title());
        for (0..2) |_| {
            f.state.queue.remove(0);
            f.t.settle(0.2);
        }
        f.state.close();
    }
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    f.state.queue.restore();
    try expectEqual(0, f.state.queue.playlist.paths.items.len);
}

test "after a drive that was gone, what is opened next is tried to its end" {
    var folder: Folder = .init();
    defer folder.deinit();
    const good = try folder.copy(Fixture.clip, "good.mkv");
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{ "/no/1.mkv", "/no/2.mkv", "/no/3.mkv", "/no/4.mkv" }, .replace);
    try f.wait(stopped);
    f.state.queue.open(&.{ "/no/1.mkv", good }, .replace);
    try f.wait(Fixture.opened);
    try std.testing.expectEqualStrings("good", f.state.queue.title());
}

test "Next pressed just as a file ends, or fails, doesn't pass over the one after it" {
    var folder: Folder = .init();
    defer folder.deinit();
    const links = try folder.links(&.{ "a.mkv", "b.mkv", "c.mkv" });
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.openLinks(links, .replace);
    try f.wait(Fixture.opened);
    f.player.seekTo(9.8, .frame);
    // The end is reached, and not yet heard of.
    try f.expectOption("eof-reached", "yes");
    f.state.queue.next();
    try f.wait(Fixture.opened);
    try expectEqual(1, f.state.queue.playlist.current.?);

    try f.state.queue.playlist.append(&.{"/no/such/film.mkv"});
    f.state.queue.play(3);
    try f.expectOption("idle-active", "yes");
    f.state.queue.play(0);
    try f.wait(Fixture.opened);
    try expectEqual(0, f.state.queue.playlist.current.?);
    try expect(!f.t.containsText("Couldn't play"));
}

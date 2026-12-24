const std = @import("std");
const app = @import("zeno-app");
const nanoui = @import("nanoui");
const Fixture = @import("Fixture.zig");
const controls_bar = @import("zeno-views").controls_bar;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

/// With all that the bar can have to show.
fn startFull(f: *Fixture, width: f32, height: f32) !void {
    try f.init(width, height);
    errdefer f.deinit();
    f.state.queue.open(&.{ Fixture.clip, Fixture.long }, .replace);
    try f.wait(Fixture.opened);
    f.state.queue.togglePause();
    f.t.typeText("ccccc");
    f.state.timer.setPlan(.{ .minutes = 90 });
    f.state.timer.start();
    try f.expectOption("pause", "yes");
    f.player.drain();
}

/// Where the part of the window is that a screen reader calls `label`.
fn named(f: *Fixture, label: []const u8) ?nanoui.ui.Rect {
    for (f.t.ctx.a11y_items.items) |item| if (std.mem.eql(u8, item.label, label)) return f.t.ctx.nodes.items[item.node_index].rect;
    return null;
}

test "nothing sticks out of the bar at any width" {
    var f: Fixture = undefined;
    try startFull(&f, 320, 400);
    defer f.deinit();
    var width: f32 = 320;
    while (width <= 940) : (width += 10) {
        f.t.resize(width, 400);
        f.t.settle(0.5);
        const bar = controls_bar.place(.{ .w = width, .h = 400 });
        var most: f32 = 0;
        for (f.t.ctx.nodes.items) |n| {
            const r = n.rect;
            const in_bar = r.y > bar.y and r.y + r.h < bar.y + bar.h and r.h <= 34;
            if (in_bar) most = @max(most, r.x + r.w);
        }
        errdefer std.debug.print("{d} wide: {d} past {d}\n", .{ width, most, bar.x + bar.w - 14 });
        // The last button always ends where the bar's room does.
        try std.testing.expectApproxEqAbs(bar.x + bar.w - 14, most, 1);
        if (width == 320 or width == 480 or width == 640 or width == 740 or width == 900) {
            var name: [16]u8 = undefined;
            try f.shoot(try std.fmt.bufPrint(&name, "bar-{d}", .{width}));
        }
    }
}

test "in a narrow window the last file is above the controls" {
    var f: Fixture = undefined;
    try startFull(&f, 480, 480);
    defer f.deinit();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    for (3..31) |i| try f.state.queue.playlist.append(&.{try std.fmt.allocPrint(arena.allocator(), "/v/A film with quite a long name, part {d}.mkv", .{i})});
    f.state.overlay.playlist = true;
    f.t.settle(0.5);
    f.state.notices.say("Speed 2x", .{});
    f.t.settle(0.3);
    const title = f.t.findText("Playlist").?;
    try expect(f.t.findText("Speed 2x").?.y > title.y + title.h);

    for (0..40) |_| f.t.scroll(240, 200, -48);
    f.t.settle(0.5);
    try f.shoot("narrow-playlist");
    const last = f.t.findText("30") orelse return error.OutOfSight;
    try expect(last.y + last.h < controls_bar.place(.{ .w = 480, .h = 480 }).y);
    // On the row, beside its number.
    f.t.click(200, last.y + last.h / 2);
    try expectEqual(29, f.state.queue.playlist.current);
}

test "all of the right-click menu can be reached in a low window" {
    var f: Fixture = undefined;
    try startFull(&f, 640, 360);
    defer f.deinit();
    f.state.overlay.openContextMenu(.{ .x = 200, .y = 100 });
    f.t.settle(0.5);
    try f.shoot("low-menu");
    for (0..20) |_| f.t.scroll(260, 180, -48);
    f.t.settle(0.5);
    const quit = f.t.findText("Quit") orelse return error.OutOfSight;
    try expect(quit.y > 0 and quit.y + quit.h < 360);
    try f.t.clickText("Quit");
    try expect(f.screen.without_window.closed);
    try expect(!f.state.overlay.menuOpen());
}

test "a low window has room for a few subtitles" {
    var f: Fixture = undefined;
    try startFull(&f, 360, 240);
    defer f.deinit();
    f.state.overlay.toggleTrackMenu(.subtitle);
    f.t.settle(0.5);
    try f.shoot("low-subtitles");
    // A row that is cut off can't be pressed.
    for ([_][]const u8{ "English", "Amharic", "French" }, [_][]const u8{ "1", "2", "3" }) |name, id| {
        try f.t.clickText(name);
        try f.expectOption("sid", id);
    }
}

test "a warning keeps off the playlist and the title bar" {
    var f: Fixture = undefined;
    try startFull(&f, 1180, 700);
    defer f.deinit();
    f.screen.without_window.title_bar = 39;
    f.state.overlay.playlist = true;
    f.state.notices.warn("Couldn't save the picture", "There is no room left on the disk, and this goes on for more than a line.");
    f.t.settle(1);
    try f.shoot("warning");
    const title = f.t.findText("Couldn't save the picture").?;
    const detail = f.t.findText("There is no room left on the disk, and this goes on for more than a line.").?;
    // As tall as its words, so that no more of the video is behind it.
    for (f.t.ctx.nodes.items) |n| if (n.rect.w == 360) try expect(n.rect.h < 90 and n.rect.y + n.rect.h > detail.y + detail.h);
    try expect(title.y >= 39 and title.x + title.w < 840);

    // The pointer holds it there, and it goes when that leaves.
    f.t.moveTo(title.x + 5, title.y + 5);
    f.t.advance(8);
    try expect(f.t.hasText("Couldn't save the picture"));
    f.t.moveTo(300, 300);
    f.t.advance(1);
    try expect(!f.t.hasText("Couldn't save the picture"));

    f.state.notices.warnUntilSeen("The computer couldn't sleep", "");
    f.t.advance(30);
    try expect(f.t.hasText("The computer couldn't sleep"));
    const stays = f.t.findText("The computer couldn't sleep").?;
    f.t.click(840 - 16 - 24, stays.y + 8);
    f.t.settle(1);
    try expect(!f.t.hasText("The computer couldn't sleep"));
}

test "a name that is cut in the playlist is told in full under the pointer" {
    var f: Fixture = undefined;
    try startFull(&f, 1180, 700);
    defer f.deinit();
    const long = "A film whose name goes on for much longer than the list is wide";
    try f.state.queue.playlist.append(&.{"/v/" ++ long ++ ".mkv"});
    f.state.overlay.playlist = true;
    f.t.settle(0.5);
    try f.t.hoverText("3");
    f.t.advance(1.5);
    try f.shoot("whole-name");
    try std.testing.expectEqualStrings(long, f.t.tooltipText().?);
    try f.t.hoverText("2");
    f.t.advance(1.5);
    try expectEqual(null, f.t.tooltipText());
}

fn expectScale(t: *const nanoui.ui.Tester) !void {
    for (t.ctx.nodes.items) |n| switch (n.content) {
        .text => |text| if (std.mem.indexOfScalar(f32, &.{ 12, 13, 16 }, text.style.size) == null) {
            std.debug.print("\"{s}\" is {d}\n", .{ text.str, text.style.size });
            return error.AnotherSize;
        },
        else => {},
    };
}

test "text comes in three sizes everywhere" {
    var f: Fixture = undefined;
    try startFull(&f, 1180, 700);
    defer f.deinit();
    f.state.overlay.playlist = true;
    f.state.notices.warn("Title", "Detail");
    for ([_]enum { context, subtitles, none }{ .context, .subtitles, .none }) |menu| {
        switch (menu) {
            .context => f.state.overlay.openContextMenu(.{ .x = 200, .y = 100 }),
            .subtitles => f.state.overlay.toggleTrackMenu(.subtitle),
            .none => {},
        }
        f.t.settle(0.5);
        try expectScale(&f.t);
        f.state.overlay.context_menu = false;
        f.state.overlay.track_menu = null;
    }
    for (std.enums.values(app.Section)) |section| {
        f.state.settings_window.show(section);
        f.settings.settle(0.5);
        try expectScale(&f.settings);
    }
}

test "the video makes room for the playlist step by step, with the panel at its edge" {
    var f: Fixture = undefined;
    try startFull(&f, 1280, 720);
    defer f.deinit();
    f.state.activity.pinned = true;
    f.t.settle(0.5);
    for ([_]bool{ true, false }) |open| {
        f.state.overlay.playlist = open;
        var steps: usize = 0;
        var before: f32 = if (open) 1280 else 940;
        for (0..60) |_| {
            f.t.frame();
            const video = named(&f, "Video").?;
            const step = if (open) before - video.w else video.w - before;
            try expect(step >= 0 and step < 60);
            if (step > 0) steps += 1;
            before = video.w;
            const bar = named(&f, "Playback").?;
            try std.testing.expectApproxEqAbs(video.w / 2, bar.x + bar.w / 2, 0.51);
            if (f.t.findText("Playlist")) |title| try expect(title.x > video.w and title.x < video.w + 40);
        }
        try expectEqual(@as(f32, if (open) 940 else 1280), before);
        try expect(steps > 12);
    }
}

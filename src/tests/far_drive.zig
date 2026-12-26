const std = @import("std");
const State = @import("zeno-app").State;
const system = @import("zeno-system");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The app as it is once it listens, with the folder "far" on a drive that
/// answers when it is told to.
const Far = struct {
    f: Fixture,
    folder: Folder,
    drive: system.TestDrive,
    news: std.atomic.Value(u32),

    /// Copies of the clip under these names. Without an extension they are
    /// folders, and other than a video's they are no videos.
    fn init(far: *Far, names: []const []const u8) !void {
        far.folder = .init();
        errdefer far.folder.deinit();
        for (names) |name| {
            if (std.fs.path.dirname(name)) |dir| try far.folder.tmp.dir.createDirPath(std.testing.io, dir);
            if (std.mem.endsWith(u8, name, ".mkv")) _ = try far.folder.copy(Fixture.clip, name) else try far.folder.tmp.dir.writeFile(std.testing.io, .{ .sub_path = name, .data = "" });
        }
        far.drive.init("/far");
        far.news = .init(0);
        try far.f.initAt(1180, 700, try far.folder.home());
        far.f.state.queue.lasting = far.drive.allocator();
        far.f.state.queue.io = far.drive.io();
        far.f.state.queue.found = .of(&far.news, ring);
    }

    fn deinit(far: *Far) void {
        far.f.deinit();
        far.drive.deinit();
        far.folder.deinit();
    }

    fn ring(news: *std.atomic.Value(u32)) void {
        _ = news.fetchAdd(1, .acq_rel);
    }

    fn open(far: *Far, name: []const u8, how: @FieldType(State, "queue").How) !void {
        far.f.state.queue.open(&.{try far.folder.path(name)}, how);
        far.f.t.frame();
    }

    /// The names in the playlist, with their folder.
    fn expectList(far: *Far, want: []const []const u8) !void {
        const got = far.f.state.queue.playlist.paths.items;
        try expectEqual(want.len, got.len);
        for (want, got) |w, g| try expect(std.mem.endsWith(u8, g, w));
    }

    fn finish(far: *Far) !void {
        far.drive.answerAll();
        try far.f.wait(allFound);
    }
};

fn allFound(f: *Fixture) bool {
    return f.state.queue.openings.items.len == 0;
}

fn atEnd(f: *Fixture) bool {
    return f.player.ended;
}

fn onSecond(f: *Fixture) bool {
    return f.state.queue.playlist.current == 1 and Fixture.opened(f);
}

/// Of a tree, up to the first film: itself, and the folder that has it.
const to_first = 2;

test "a slow drive never holds up the window, and the first film plays before the rest is found" {
    var far: Far = undefined;
    try far.init(&.{ "far/A/a.mkv", "far/B/b.mkv", "far/C/c.mkv" });
    defer far.deinit();
    const f = &far.f;
    try far.open("far", .replace);
    try far.drive.waitForQuestions(1);
    try expect(f.state.queue.isOpening() and !f.player.open);

    far.drive.answer(to_first);
    try f.wait(Fixture.opened);
    try expectEqualStrings("a", f.state.queue.title());
    try far.expectList(&.{"A/a.mkv"});

    try far.finish();
    try far.expectList(&.{ "A/a.mkv", "B/b.mkv", "C/c.mkv" });
    try expectEqual(0, f.state.queue.playlist.current);
    try expect(!far.drive.wasFrozen());
}

test "a film opened from a slow drive is the one that plays, among those of its folder" {
    var far: Far = undefined;
    try far.init(&.{ "far/a.mkv", "far/b.mkv", "far/c.mkv" });
    defer far.deinit();
    try far.open("far/b.mkv", .replace);
    far.drive.answerAll();
    try far.f.wait(Fixture.opened);
    try expectEqualStrings("b", far.f.state.queue.title());
    try far.expectList(&.{ "a.mkv", "b.mkv", "c.mkv" });
    try expect(!far.drive.wasFrozen());
}

test "a drive that never answers keeps nobody from playing something else, or from quitting" {
    var far: Far = undefined;
    try far.init(&.{ "far/a.mkv", "near/b.mkv" });
    {
        errdefer far.deinit();
        try far.open("far", .replace);
        try far.drive.waitForQuestions(1);
        try far.open("near", .replace);
        try far.f.wait(Fixture.opened);
        try far.expectList(&.{"near/b.mkv"});
        // Its answer comes too late to matter.
        try expect(allFound(&far.f));

        try far.open("far", .replace);
        try far.drive.waitForQuestions(2);
    }
    far.f.deinit();
    try expect(far.drive.isInUse());
    far.drive.deinit();
    far.folder.deinit();
}

test "quitting is safe wherever the search has got to" {
    for (0..5) |answers| {
        var far: Far = undefined;
        try far.init(&.{ "far/A/a.mkv", "far/B/b.mkv", "far/C/c.mkv" });
        defer far.deinit();
        try far.open("far", .replace);
        far.drive.answer(answers);
        try far.drive.waitForQuestions(@min(answers + 1, 4));
        if (answers % 2 == 0) far.f.state.queue.take();
        far.f.t.frame();
    }
}

test "what is added while a folder is looked through comes after all of it" {
    var far: Far = undefined;
    try far.init(&.{ "far/A/a.mkv", "far/B/b.mkv", "near/x.mkv" });
    defer far.deinit();
    try far.open("far", .replace);
    far.drive.answer(to_first);
    try far.f.wait(Fixture.opened);
    try far.open("near/x.mkv", .add);
    far.f.state.queue.take();
    try far.expectList(&.{"A/a.mkv"});

    try far.finish();
    try far.expectList(&.{ "A/a.mkv", "B/b.mkv", "near/x.mkv" });
    try expectEqual(0, far.f.state.queue.playlist.current);
}

test "a film that ends before the next is found goes on with it" {
    var far: Far = undefined;
    try far.init(&.{ "far/A/a.mkv", "far/B/b.mkv" });
    defer far.deinit();
    const f = &far.f;
    try far.open("far", .replace);
    far.drive.answer(to_first);
    try f.wait(Fixture.opened);
    f.player.seekTo(9.8, .frame);
    try f.wait(atEnd);
    try expectEqual(0, f.state.queue.playlist.current);
    far.drive.answerAll();
    try f.wait(onSecond);
}

test "whoever goes back in a film that ended isn't torn away when more is found" {
    var far: Far = undefined;
    try far.init(&.{ "far/A/a.mkv", "far/B/b.mkv" });
    defer far.deinit();
    const f = &far.f;
    try far.open("far", .replace);
    far.drive.answer(to_first);
    try f.wait(Fixture.opened);
    f.player.seekTo(9.8, .frame);
    try f.wait(atEnd);
    f.player.seekTo(1, .frame);
    f.player.setPaused(true);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return !x.player.ended;
        }
    }.done);
    try far.finish();
    try far.expectList(&.{ "A/a.mkv", "B/b.mkv" });
    try expectEqual(0, f.state.queue.playlist.current);
}

test "a film that can't be played is passed over once there is another" {
    var far: Far = undefined;
    try far.init(&.{ "far/A/broken.mp4", "far/B/b.mkv" });
    defer far.deinit();
    const f = &far.f;
    try far.open("far", .replace);
    far.drive.answer(to_first);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.state.notices.warnings.items.len > 0;
        }
    }.done);
    try expect(!f.player.open);
    far.drive.answerAll();
    try f.wait(onSecond);
}

test "a timer for the end of the playlist waits until it is known that nothing follows" {
    var far: Far = undefined;
    try far.init(&.{ "far/A/a.mkv", "far/B/note.txt" });
    defer far.deinit();
    const f = &far.f;
    f.state.timer.setPlan(.{ .when = .playlist, .action = .quit });
    f.state.timer.start();
    try far.open("far", .replace);
    far.drive.answer(to_first);
    try f.wait(Fixture.opened);
    f.player.seekTo(9.8, .frame);
    try f.wait(atEnd);
    try expect(!f.state.timer.running.?.isLastCall());
    try far.finish();
    try expect(f.state.timer.running.?.isLastCall());
}

test "files taken out, and Next, work while more are found" {
    var far: Far = undefined;
    try far.init(&.{ "far/A/a.mkv", "far/A/b.mkv", "far/B/c.mkv" });
    defer far.deinit();
    const f = &far.f;
    try far.open("far", .replace);
    far.drive.answer(to_first);
    try f.wait(Fixture.opened);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.state.queue.playlist.paths.items.len == 2;
        }
    }.done);
    f.state.queue.next();
    try expectEqualStrings("b", f.state.queue.title());
    f.state.queue.remove(0);
    f.t.settle(0.1);
    f.state.queue.remove(0);
    f.t.settle(0.1);
    try far.expectList(&.{});

    try far.finish();
    try far.expectList(&.{"B/c.mkv"});
    f.state.queue.next();
    try expectEqualStrings("c", f.state.queue.title());
}

test "a slow drive with nothing to play on it says so, and one with something says what it opens" {
    var far: Far = undefined;
    try far.init(&.{ "far/note.txt", "near/b.mkv" });
    defer far.deinit();
    const f = &far.f;
    try far.open("far", .replace);
    f.state.queue.tellOfOpening();
    f.t.advance(1.2);
    try expect(f.t.hasText("Opening far…"));
    try expect(!f.t.hasText("Drop videos, folders or links here"));
    try f.shoot("opening-far");
    try far.finish();
    try expectEqualStrings("Nothing to play in that", f.state.notices.warnings.items[0].title);
    f.t.settle(0.5);
    try expect(f.t.hasText("Drop videos, folders or links here"));

    // By then something may have been found.
    try far.open("near", .replace);
    try f.wait(Fixture.opened);
    f.state.queue.tellOfOpening();
    try expectEqualStrings("b", f.state.notices.message.slice());
}

test "subtitles from a slow drive go to the film they were dropped on, or to none" {
    var far: Far = undefined;
    try far.init(&.{ "near/a.mkv", "near/b.mkv" });
    defer far.deinit();
    const f = &far.f;
    try far.folder.tmp.dir.createDirPath(std.testing.io, "far");
    _ = try far.folder.copy(Fixture.subtitle, "far/x.srt");
    try far.open("near", .replace);
    try f.wait(Fixture.opened);
    const tracks = f.player.tracks.len;
    try far.open("far/x.srt", .replace);
    try far.drive.waitForQuestions(1);
    f.state.queue.next();
    try f.wait(onSecond);
    try far.finish();
    try expectEqualStrings("The subtitles weren't added", f.state.notices.warnings.items[0].title);
    try expectEqual(tracks, f.player.tracks.len);

    try far.open("far/x.srt", .replace);
    try far.finish();
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return for (x.player.tracks) |track| {
                if (track.kind == .subtitle and track.selected and track.external) break true;
            } else false;
        }
    }.done);
    try far.expectList(&.{ "near/a.mkv", "near/b.mkv" });
}

test "the last playlist is kept whole, not as much of it as was found first" {
    var far: Far = undefined;
    try far.init(&.{ "far/A/a.mkv", "far/B/b.mkv", "far/C/c.mkv" });
    defer far.deinit();
    try far.open("far", .replace);
    far.drive.answer(to_first);
    try far.f.wait(Fixture.opened);
    try far.finish();
    try far.f.wait(struct {
        fn whole(f: *Fixture) bool {
            var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
            defer arena.deinit();
            const last = f.state.memory.session(arena.allocator());
            return last.paths.len == 3 and last.current == 0;
        }
    }.whole);
}

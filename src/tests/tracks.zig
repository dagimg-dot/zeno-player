const std = @import("std");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const core = @import("zeno-core");
const system = @import("zeno-system");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

fn selected(f: *Fixture, kind: core.Track.Kind) ?i64 {
    for (f.player.tracks) |t| if (t.kind == kind and t.selected) return t.id;
    return null;
}

test "the menu lists the video's subtitles and the one found beside it" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    try expectEqual(3, f.player.trackCount(.subtitle));

    f.state.overlay.toggleTrackMenu(.subtitle);
    f.t.settle(0.5);
    for ([_][]const u8{ "Off", "English", "Amharic", "French", "Add subtitle file…" }) |label| try expect(f.t.hasText(label));
    try f.shoot("subtitles");

    try f.t.clickText("Amharic");
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return selected(x, .subtitle) == 2;
        }
    }.done);
    // Still open, to try another.
    try expectEqual(.subtitle, f.state.overlay.track_menu.?);
    try f.t.clickText("Off");
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return selected(x, .subtitle) == null;
        }
    }.done);
}

test "the other audio track can be chosen" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.overlay.toggleTrackMenu(.audio);
    f.t.settle(0.5);
    try f.shoot("audio");
    try f.t.clickText("Japanese");
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return selected(x, .audio) == 2;
        }
    }.done);
}

test "a subtitle file dropped on a playing video is added and shown" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    const files = f.state.queue.playlist.paths.items.len;
    var folder: Folder = .init();
    defer folder.deinit();
    f.state.queue.open(&.{try folder.copy(Fixture.subtitle, "elsewhere.srt")}, .replace);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.trackCount(.subtitle) == 4 and selected(x, .subtitle) == 4;
        }
    }.done);
    try expectEqual(files, f.state.queue.playlist.paths.items.len);
}

test "a subtitle opened together with its video is shown with it" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    var folder: Folder = .init();
    defer folder.deinit();
    const language_in_video = "eng";
    f.state.memory.settings.subtitle_language = .init(language_in_video);
    f.state.tracks.subtitles_off = true;
    f.state.queue.open(&.{ Fixture.clip, try folder.copy(Fixture.subtitle, "unrelated name.srt") }, .replace);
    try f.wait(Fixture.opened);
    try expectEqual(4, f.player.trackCount(.subtitle));
    for (f.player.tracks) |t| if (t.kind == .subtitle and t.selected) try expect(std.mem.endsWith(u8, t.file, "unrelated name.srt"));
    try expect(selected(&f, .subtitle) != null);
}

test "another episode's subtitles are left out" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    var folder: Folder = .init();
    defer folder.deinit();
    for ([_][]const u8{ "Show E1.srt", "Show E1.1080p.srt", "Show E10.srt", "Show E100.en.srt" }) |name| _ = try folder.copy(Fixture.subtitle, name);
    f.state.queue.open(&.{try folder.copy(Fixture.clip, "Show E1.mkv")}, .replace);
    // Two inside it, and its own two beside it.
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.duration > 0 and x.player.trackCount(.subtitle) == 4;
        }
    }.done);
    for (f.player.tracks) |t| if (t.external) try std.testing.expect(std.mem.find(u8, t.file, "Show E1.") != null);
}

test "the language picked is used in the next file and leads its menu, and Off stays off" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{ Fixture.clip, Fixture.clip }, .replace);
    try f.wait(Fixture.opened);
    f.state.overlay.toggleTrackMenu(.subtitle);
    f.t.settle(0.5);
    try f.t.clickText("Amharic");
    f.state.tracks.select(.audio, 2);
    f.t.settle(0.5);
    // The rows stay where they are while one is being picked.
    try expect(f.t.findText("English").?.y < f.t.findText("Amharic").?.y);
    try std.testing.expectEqualStrings("amh", f.state.memory.settings.subtitle_language.slice());

    f.state.queue.play(1);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return Fixture.opened(x) and selected(x, .subtitle) == 2 and selected(x, .audio) == 2;
        }
    }.done);
    f.state.overlay.toggleTrackMenu(.subtitle);
    f.t.settle(0.5);
    try expect(f.t.findText("Amharic").?.y < f.t.findText("English").?.y);

    f.state.tracks.select(.subtitle, null);
    f.state.queue.play(0);
    try f.wait(Fixture.opened);
    try expectEqual(null, selected(&f, .subtitle));
    try std.testing.expectEqualStrings("amh", f.state.memory.settings.subtitle_language.slice());
}

test "tracks a site has titled alike can be told apart, and hovering shows the title" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.queue.togglePause();
    f.t.settle(0.5);
    const ad = "T4TSA.cc \u{2013} Download Movies & TV Series, \u{12A0}\u{121B}\u{122D}\u{129B}, for Free in 1080p and 4K";
    var tracks: [8]core.Track = undefined;
    for (&tracks, 1..) |*t, id| t.* = .{ .kind = .subtitle, .id = @intCast(id), .title = ad, .lang = if (id % 4 == 3) "ind" else "eng", .default = true, .selected = id == 1 };
    tracks[3].forced = true;
    tracks[4].hearing_impaired = true;
    const real = f.player.tracks;
    f.player.tracks = &tracks;
    defer f.player.tracks = real;
    f.state.overlay.toggleTrackMenu(.subtitle);
    f.t.settle(1);
    for ([_][]const u8{ "English 1", "English 6", "Indonesian 1", "Indonesian 2", "Forced", "For the hard of hearing" }) |text| try expect(f.t.hasText(text));
    try expectEqual(null, f.t.findText(ad));
    // No name is cut, nor runs into what is beside it.
    const name = f.t.findText("English 4").?;
    const detail = f.t.findText("For the hard of hearing").?;
    try expect(name.x + name.w + 8 <= detail.x);

    f.t.settle(1);
    // Its Amharic font is being found.
    try std.testing.io.sleep(.fromMilliseconds(100), .awake);
    try f.t.hoverText("English 2");
    f.t.advance(1);
    try expect(std.mem.startsWith(u8, f.t.tooltipText().?, ad));
    const tip = f.t.tooltipRect().?;
    try expect(tip.h > 2 * 15 and tip.x >= 0 and tip.x + tip.w <= 1180 and tip.y + tip.h <= 700);
    try f.shoot("track-menu");
}

test "a picked language is saved at once, not only on quitting" {
    var folder: Folder = .init();
    defer folder.deinit();
    const at = try folder.home();
    var f: Fixture = undefined;
    try f.initAt(1180, 700, at);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.tracks.select(.subtitle, 2);
    f.state.tracks.select(.audio, 2);
    const saved = system.settings.load(std.testing.io, folder.arena.allocator(), at).settings;
    try std.testing.expectEqualStrings("amh", saved.subtitle_language.slice());
    try std.testing.expectEqualStrings("jpn", saved.audio_language.slice());
}

test "subtitles in a folder beside the video are found, however it is written" {
    var folder: Folder = .init();
    defer folder.deinit();
    try folder.tmp.dir.createDirPath(std.testing.io, "SUBS");
    _ = try folder.copy(Fixture.subtitle, "SUBS/Film.srt");
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{try folder.copy(Fixture.clip, "Film.mkv")}, .replace);
    // Two inside it, and one in the folder.
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.duration > 0 and x.player.trackCount(.subtitle) == 3;
        }
    }.done);

    // The next one's folder is looked for anew.
    f.state.queue.open(&.{ Fixture.clip, Fixture.long }, .replace);
    try f.wait(Fixture.opened);
    try expectEqual(3, f.player.trackCount(.subtitle));
}

test "subtitles from elsewhere opened with several videos are not lost in silence" {
    var folder: Folder = .init();
    defer folder.deinit();
    try folder.tmp.dir.createDirPath(std.testing.io, "Downloads");
    const one = try folder.copy(Fixture.clip, "E1.mkv");
    const two = try folder.copy(Fixture.clip, "E2.mkv");
    const beside = try folder.copy(Fixture.subtitle, "E1.srt");
    const elsewhere = try folder.copy(Fixture.subtitle, "Downloads/E1.srt");
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{ one, two, beside }, .replace);
    try f.wait(Fixture.opened);
    try expect(!f.t.hasText("Some subtitles weren't added"));
    f.state.queue.open(&.{ one, two, elsewhere }, .replace);
    try f.wait(Fixture.opened);
    try expect(f.t.hasText("Some subtitles weren't added"));
}

test "a language Zeno has no name for is remembered too" {
    var tracks = [_]core.Track{
        .{ .id = 1, .kind = .subtitle, .lang = "eng" },
        .{ .id = 2, .kind = .subtitle, .lang = "nah" },
    };
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const own = f.player.tracks;
    defer f.player.tracks = own;
    f.player.tracks = &tracks;
    f.state.tracks.select(.subtitle, 2);
    try std.testing.expectEqualStrings("nah", f.state.memory.settings.subtitle_language.slice());
    try expectEqual(2, core.track_list.inLanguage(&tracks, .subtitle, "nah").?);
    f.state.tracks.renew();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try expectEqual(2, (try f.state.tracks.rows(arena.allocator(), .subtitle))[0].id);
}

test "a subtitle file with nothing in it is told of, and one picked for another video isn't added" {
    var folder: Folder = .init();
    defer folder.deinit();
    try folder.tmp.dir.writeFile(std.testing.io, .{ .sub_path = "empty.srt", .data = "nothing like subtitles" });
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{ Fixture.clip, Fixture.long }, .replace);
    try f.wait(Fixture.opened);
    f.state.tracks.addSubtitles(&.{try folder.path("empty.srt")});
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.t.hasText("Couldn't add the subtitles");
        }
    }.done);

    const picker = &f.state.picker;
    picker.purpose = .add_subtitles;
    picker.file = f.state.queue.files_opened;
    f.state.queue.next();
    try f.wait(Fixture.playing);
    const request = try std.testing.allocator.create(system.picker.Request);
    request.* = .{ .arena = .init(std.testing.allocator), .options = .{ .title = "" }, .done = undefined, .paths = &.{Fixture.subtitle} };
    picker.request = request;
    picker.answer();
    f.t.settle(0.3);
    try expect(f.t.hasText("The subtitles weren't added"));
    try expectEqual(0, f.player.trackCount(.subtitle));
}

test "the menu's mark follows a choice made elsewhere, also while paused" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.player.setPaused(true);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.paused;
        }
    }.done);
    f.t.settle(0.5);
    try expect(!f.state.activity.shows(&f.player));

    f.player.selectTrack(.subtitle, 2);
    for (0..1000) |_| {
        f.player.drain();
        if (selected(&f, .subtitle) == 2) break;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    // It asks for a frame, though nothing else moves.
    try expect(f.state.activity.shows(&f.player));
}

test "the audio menu goes away with a file that has only one track" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{ Fixture.clip, Fixture.long }, .replace);
    try f.wait(Fixture.playing);
    f.state.overlay.toggleTrackMenu(.audio);
    f.t.settle(0.3);
    try expect(f.state.overlay.menuOpen());
    f.state.queue.next();
    try f.wait(Fixture.playing);
    f.t.settle(0.3);
    try expect(!f.state.overlay.menuOpen());
}

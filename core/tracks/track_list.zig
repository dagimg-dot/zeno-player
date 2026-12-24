const std = @import("std");
const language = @import("language.zig");
const media = @import("../files/media.zig");
const Track = @import("Track.zig");

pub const Row = struct {
    id: i64,
    selected: bool,
    name: []const u8,
    is_language: bool,
    detail: []const u8,
    /// The title as the file has it, with all that is known of the track.
    full: []const u8,
};

pub fn arrange(a: std.mem.Allocator, tracks: []const Track, kind: Track.Kind, first: []const u8) error{OutOfMemory}![]const Row {
    var rows: std.ArrayList(Row) = .empty;
    const common: Common = .of(tracks, kind);
    for (tracks) |t| {
        if (t.kind != kind) continue;
        const title = if (common.title or isAdvert(t.title) or isEnding(t)) "" else t.title;
        const lang = language.name(t.lang);
        try rows.append(a, .{
            .id = t.id,
            .selected = t.selected,
            .name = try nameOf(a, t, title),
            .is_language = lang != null,
            .detail = try describe(a, t, if (lang != null) title else "", !common.default),
            .full = try describe(a, t, if (t.file.len > 0) std.fs.path.basename(t.file) else t.title, true),
        });
    }
    const leader = language.name(first) orelse "";
    const sorted = try gather(a, rows.items, leader);
    try number(a, sorted);
    return sorted;
}

pub fn inLanguage(tracks: []const Track, kind: Track.Kind, code: []const u8) ?i64 {
    const wanted = language.name(code) orelse return null;
    var forced: ?i64 = null;
    var full: ?i64 = null;
    for (tracks) |t| {
        if (t.kind != kind or !std.mem.eql(u8, language.name(t.lang) orelse continue, wanted)) continue;
        if (t.selected) return null;
        const slot = if (t.forced) &forced else &full;
        if (slot.* == null) slot.* = t.id;
    }
    return full orelse forced;
}

const Common = struct {
    title: bool,
    default: bool,

    fn of(tracks: []const Track, kind: Track.Kind) Common {
        var one: ?Track = null;
        var count: usize = 0;
        var c: Common = .{ .title = true, .default = true };
        for (tracks) |t| {
            if (t.kind != kind) continue;
            count += 1;
            const seen = one orelse {
                one = t;
                c.default = t.default;
                continue;
            };
            if (!std.mem.eql(u8, seen.title, t.title)) c.title = false;
            if (!t.default) c.default = false;
        }
        // Alone, its title may still say something; that it is the default can't.
        return if (count < 2) .{ .title = false, .default = true } else c;
    }
};

fn nameOf(a: std.mem.Allocator, t: Track, title: []const u8) ![]const u8 {
    if (language.name(t.lang)) |l| return l;
    if (title.len > 0) return title;
    if (t.lang.len > 0 and !std.mem.eql(u8, t.lang, "und")) return t.lang;
    return std.fmt.allocPrint(a, "Track {d}", .{t.id});
}

fn describe(a: std.mem.Allocator, t: Track, title: []const u8, say_default: bool) ![]const u8 {
    var parts: std.ArrayList([]const u8) = .empty;
    const own_name = language.name(t.lang) orelse "";
    if (title.len > 0 and !std.ascii.eqlIgnoreCase(title, own_name)) try parts.append(a, title);
    if (t.forced and !holds(title, "forced")) try parts.append(a, "Forced");
    if (t.hearing_impaired and !holds(title, "sdh") and !holds(title, "hearing")) try parts.append(a, "For the hard of hearing");
    if (t.visual_impaired and !holds(title, "descri")) try parts.append(a, "Audio description");
    if (t.kind == .audio) switch (t.channels) {
        0 => {},
        1 => try parts.append(a, "Mono"),
        2 => try parts.append(a, "Stereo"),
        6 => try parts.append(a, "5.1"),
        8 => try parts.append(a, "7.1"),
        else => |n| try parts.append(a, try std.fmt.allocPrint(a, "{d} channels", .{n})),
    };
    if (t.default and say_default) try parts.append(a, "Default");
    if (t.external and title.len == 0) try parts.append(a, "From a file");
    return std.mem.join(a, ", ", parts.items);
}

fn holds(text: []const u8, word: []const u8) bool {
    return std.ascii.findIgnoreCase(text, word) != null;
}

fn isAdvert(title: []const u8) bool {
    if (holds(title, "://") or holds(title, "www.")) return true;
    const endings = std.StaticStringMapWithEql(void, std.ascii.eqlIgnoreCase).initComptime(.{
        .{"com"},  .{"net"}, .{"org"},  .{"cc"},     .{"io"},   .{"me"},  .{"tv"},  .{"to"},   .{"ws"},   .{"in"},
        .{"info"}, .{"xyz"}, .{"site"}, .{"online"}, .{"club"}, .{"lol"}, .{"app"}, .{"link"}, .{"life"}, .{"biz"},
    });
    var words = std.mem.tokenizeAny(u8, title, " \t[](){}<>|,;:!");
    while (words.next()) |word| {
        const dot = std.mem.lastIndexOfScalar(u8, word, '.') orelse continue;
        if (dot > 0 and endings.has(word[dot + 1 ..])) return true;
    }
    return false;
}

/// Whether a file's track is titled with only the end of the file's name,
/// as mpv does for "Film.fr.srt" beside "Film.mkv": "fr.srt".
fn isEnding(t: Track) bool {
    if (!t.external or media.kindOf(t.title) != .subtitle) return false;
    return language.name(std.fs.path.stem(t.title)) != null;
}

fn gather(a: std.mem.Allocator, rows: []const Row, leader: []const u8) ![]Row {
    var out: std.ArrayList(Row) = try .initCapacity(a, rows.len);
    for (rows) |r| if (std.mem.eql(u8, r.name, leader)) out.appendAssumeCapacity(r);
    for (rows, 0..) |r, i| {
        if (std.mem.eql(u8, r.name, leader)) continue;
        for (rows[0..i]) |before| {
            if (std.mem.eql(u8, before.name, r.name)) break;
        } else for (rows[i..]) |same| if (std.mem.eql(u8, same.name, r.name)) out.appendAssumeCapacity(same);
    }
    return out.items;
}

fn number(a: std.mem.Allocator, rows: []Row) !void {
    var from: usize = 0;
    while (from < rows.len) {
        const name = rows[from].name;
        var to = from + 1;
        while (to < rows.len and std.mem.eql(u8, rows[to].name, name)) to += 1;
        const group = rows[from..to];
        from = to;
        if (!twins(group)) continue;
        for (group, 1..) |*r, n| r.name = try std.fmt.allocPrint(a, "{s} {d}", .{ name, n });
    }
}

fn twins(group: []const Row) bool {
    for (group, 0..) |r, i| for (group[0..i]) |other| {
        if (std.mem.eql(u8, r.detail, other.detail)) return true;
    };
    return false;
}

const testing = std.testing;

fn expectRows(tracks: []const Track, first: []const u8, want: []const [2][]const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const rows = try arrange(arena.allocator(), tracks, tracks[0].kind, first);
    try testing.expectEqual(want.len, rows.len);
    for (want, rows) |w, r| {
        try testing.expectEqualStrings(w[0], r.name);
        try testing.expectEqualStrings(w[1], r.detail);
    }
}

fn sub(id: i64, lang: []const u8, title: []const u8) Track {
    return .{ .kind = .subtitle, .id = id, .lang = lang, .title = title };
}

test "tracks a site has titled alike are numbered, by language, with what differs" {
    const ad = "T4TSA.cc - Download Movies";
    var tracks = [_]Track{ sub(1, "eng", ad), sub(2, "eng", ad), sub(3, "ind", ad), sub(4, "eng", ad) };
    tracks[1].forced = true;
    tracks[3].hearing_impaired = true;
    for (&tracks) |*t| t.default = true; // so it tells nothing
    try expectRows(&tracks, "", &.{ .{ "English", "" }, .{ "English", "Forced" }, .{ "English", "For the hard of hearing" }, .{ "Indonesian", "" } });
    tracks[1].forced = false;
    try expectRows(&tracks, "id", &.{ .{ "Indonesian", "" }, .{ "English 1", "" }, .{ "English 2", "" }, .{ "English 3", "For the hard of hearing" } });
}

test "the whole title is kept, whatever the menu hides" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var t = sub(1, "eng", "T4TSA.cc - Download Movies");
    t.default = true;
    const rows = try arrange(arena.allocator(), &.{t}, .subtitle, "");
    try testing.expectEqualStrings("", rows[0].detail);
    try testing.expectEqualStrings("T4TSA.cc - Download Movies, Default", rows[0].full);
}

test "a title that says something stays, and isn't said twice" {
    var tracks = [_]Track{ sub(1, "eng", "English"), sub(2, "eng", "Signs & Songs"), sub(3, "eng", "SDH"), sub(4, "eng", "Forced only") };
    tracks[0].default = true;
    tracks[2].hearing_impaired = true;
    tracks[3].forced = true;
    try expectRows(&tracks, "", &.{ .{ "English", "Default" }, .{ "English", "Signs & Songs" }, .{ "English", "SDH" }, .{ "English", "Forced only" } });
}

test "without a language it goes by its title, then its number" {
    var beside = sub(3, "", "www.site.com");
    beside.external = true;
    try expectRows(&.{ sub(1, "", "Film.1080p.srt"), sub(2, "und", ""), beside, sub(4, "xx", "") }, "", &.{ .{ "Film.1080p.srt", "" }, .{ "Track 2", "" }, .{ "Track 3", "From a file" }, .{ "xx", "" } });
}

test "a file beside the video is said to be one, and named in full" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var t = sub(1, "fra", "fr.srt");
    t.external = true;
    t.file = "/v/Film.fr.srt";
    const rows = try arrange(arena.allocator(), &.{t}, .subtitle, "");
    try testing.expectEqualStrings("From a file", rows[0].detail);
    try testing.expectEqualStrings("Film.fr.srt", rows[0].full);
}

test "audio tracks tell the shape of their sound" {
    const tracks = [_]Track{
        .{ .kind = .audio, .id = 1, .lang = "jpn", .channels = 6 },
        .{ .kind = .audio, .id = 2, .lang = "eng", .channels = 2, .title = "Commentary" },
        .{ .kind = .audio, .id = 3, .lang = "eng", .channels = 2, .title = "Commentary" },
    };
    try expectRows(&tracks, "", &.{ .{ "Japanese", "5.1" }, .{ "English 1", "Commentary, Stereo" }, .{ "English 2", "Commentary, Stereo" } });
}

test "a language is changed to only when it isn't in use, forced ones last" {
    var tracks = [_]Track{ sub(1, "eng", ""), sub(2, "amh", ""), sub(3, "am", "") };
    tracks[0].selected = true;
    tracks[1].forced = true;
    try testing.expectEqual(3, inLanguage(&tracks, .subtitle, "amh").?);
    tracks[2].lang = "fra";
    try testing.expectEqual(2, inLanguage(&tracks, .subtitle, "amh").?);
    try testing.expectEqual(null, inLanguage(&tracks, .subtitle, "eng"));
    try testing.expectEqual(null, inLanguage(&tracks, .subtitle, "jpn"));
    try testing.expectEqual(null, inLanguage(&tracks, .subtitle, ""));
    try testing.expectEqual(null, inLanguage(&tracks, .audio, "amh"));
}

test "an address is an advert, a file's name is not" {
    for ([_][]const u8{ "T4TSA.cc – Download", "[YTS.MX] yts.me", "Visit www.example.example", "https://a.b/c" }) |ad| try testing.expect(isAdvert(ad));
    for ([_][]const u8{ "Film.1080p.WEB.srt", "Signs & Songs", "Dr. No", "E1.en.srt", "", ".com", "Mr. in the end." }) |ok| try testing.expect(!isAdvert(ok));
}

const std = @import("std");
const uri = @import("uri.zig");
const Text = @import("../text.zig").Text;

pub const Kind = enum {
    video,
    audio,
    subtitle,
    playlist,
    other,

    pub fn plays(k: Kind) bool {
        return k == .video or k == .audio;
    }
};

pub const subtitle_extensions = [_][]const u8{ "srt", "ass", "ssa", "vtt", "sub", "idx", "sup", "smi", "ttml", "lrc" };
pub const playlist_extensions = [_][]const u8{ "m3u", "m3u8" };
pub const video_extensions = [_][]const u8{
    "mkv", "mp4", "webm", "avi", "mov",  "m4v",  "ts",  "m2ts", "mts",  "mpg", "mpeg",
    "wmv", "flv", "ogv",  "3gp", "vob",  "mxf",  "asf", "rm",   "rmvb", "f4v", "divx",
    "m2v", "y4m", "dv",   "nut", "hevc", "h264", "ivf",
};
pub const audio_extensions = [_][]const u8{ "mp3", "flac", "m4a", "ogg", "opus", "wav", "aac", "wma", "mka", "aiff", "ape", "wv" };

const kinds: std.StaticStringMapWithEql(Kind, std.ascii.eqlIgnoreCase) = blk: {
    @setEvalBranchQuota(20_000);
    const groups = .{
        .{ Kind.video, video_extensions },
        .{ Kind.audio, audio_extensions },
        .{ Kind.subtitle, subtitle_extensions },
        .{ Kind.playlist, playlist_extensions },
    };
    var list: []const struct { []const u8, Kind } = &.{};
    for (groups) |g| for (g[1]) |ext| {
        list = list ++ .{.{ ext, g[0] }};
    };
    break :blk .initComptime(list);
};

pub fn kindOf(path: []const u8) Kind {
    const ext = std.fs.path.extension(path);
    return if (ext.len < 2) .other else kinds.get(ext[1..]) orelse .other;
}

/// A link that leads to no file by name is called by its address.
pub fn title(path: []const u8) []const u8 {
    if (uri.isLink(path)) return if (fileIn(path)) |file| std.fs.path.stem(file) else address(path);
    const name = std.fs.path.basename(path);
    return if (kindOf(name) == .other) name else std.fs.path.stem(name);
}

/// The video or song a link names, as in "https://example.com/film.mkv?key=1".
pub fn fileIn(link: []const u8) ?[]const u8 {
    const name = std.fs.path.basename(link[0 .. std.mem.indexOfAny(u8, link, "?#") orelse link.len]);
    return if (kindOf(name).plays()) name else null;
}

/// Without what all of them have, and the password some do.
fn address(link: []const u8) []const u8 {
    var rest = link[std.mem.indexOf(u8, link, "://").? + 3 ..];
    const host_end = std.mem.indexOfAny(u8, rest, "/?#") orelse rest.len;
    if (std.mem.lastIndexOfScalar(u8, rest[0..host_end], '@')) |at| rest = rest[at + 1 ..];
    return std.mem.trimEnd(u8, std.mem.cutPrefix(u8, rest, "www.") orelse rest, "/");
}

/// `name` is that of the video.
pub fn pictureName(a: std.mem.Allocator, name: []const u8, seconds: f64) error{OutOfMemory}![:0]u8 {
    const ms: u64 = @intFromFloat(@round(std.math.clamp(seconds, 0, 1e6) * 1000));
    // Names end at 255 bytes, and the time has to go in.
    const short: Text(220) = .init(name);
    const whole = try std.fmt.allocPrintSentinel(a, "{s} {d}-{d:0>2}-{d:0>2}.{d:0>3}.png", .{ short.slice(), ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000 }, 0);
    // That of a page may have any letter.
    std.mem.replaceScalar(u8, whole, '/', '-');
    return whole;
}

test "a picture is named by its video and time" {
    const name = try pictureName(std.testing.allocator, "AC/DC E1", 3725.0417);
    defer std.testing.allocator.free(name);
    try std.testing.expectEqualStrings("AC-DC E1 1-02-05.042.png", name);
}

test "a picture of a video with the longest name still has a name that can be saved" {
    const letters: [83][3]u8 = @splat("ፊ".*);
    const name = try pictureName(std.testing.allocator, @ptrCast(&letters), 1e9);
    defer std.testing.allocator.free(name);
    try std.testing.expect(name.len < 250);
    try std.testing.expect(std.unicode.utf8ValidateSlice(name));
    try std.testing.expect(std.mem.endsWith(u8, name, "ፊ 277-46-40.000.png"));
}

pub const Relation = enum {
    /// The video's name, and at most a language: "Film.srt", "Film.en.srt".
    named,
    /// The video's name with more round it: "Film.1080p.srt".
    loose,
    /// It holds the video's name, but its number goes on: "E10" for "E1".
    other_episode,
    unrelated,
};

pub fn subtitleOf(video: []const u8, subtitle: []const u8) Relation {
    const name = title(video);
    const other = std.fs.path.basename(subtitle);
    if (name.len == 0) return .unrelated;
    var from: usize = 0;
    var held = false;
    while (std.ascii.findIgnoreCasePos(other, from, name)) |at| : (from = at + 1) {
        held = true;
        const end = at + name.len;
        const goes_on = end < other.len and digit(name[name.len - 1]) and digit(other[end]);
        const began_before = at > 0 and digit(name[0]) and digit(other[at - 1]);
        if (goes_on or began_before) continue;
        const stem = std.fs.path.stem(other);
        return if (at == 0 and isLanguage(stem[@min(end, stem.len)..])) .named else .loose;
    }
    return if (held) .other_episode else .unrelated;
}

/// "", ".en", ".eng" or ".pt-BR".
fn isLanguage(rest: []const u8) bool {
    if (rest.len == 0) return true;
    if (rest[0] != '.') return false;
    const code = std.mem.sliceTo(rest[1..], '-');
    if (code.len < 2 or code.len > 3) return false;
    for (code) |ch| if (!std.ascii.isAlphabetic(ch)) return false;
    return true;
}

const digit = std.ascii.isDigit;

test "a longer number in a subtitle's name is another episode" {
    const expectEqual = std.testing.expectEqual;
    try expectEqual(.other_episode, subtitleOf("/v/Show E1.mkv", "/v/Show E10.en.srt"));
    try expectEqual(.other_episode, subtitleOf("/v/1.mkv", "/v/11.srt"));
    try expectEqual(.named, subtitleOf("/v/Show E1.mkv", "/v/show e1.en.srt"));
    try expectEqual(.named, subtitleOf("/v/Show E10.mkv", "/v/Show E10.srt"));
    try expectEqual(.named, subtitleOf("/v/Film.mkv", "Film.pt-BR.srt"));
    try expectEqual(.loose, subtitleOf("/v/Film.mkv", "/v/Film2.srt"));
    try expectEqual(.loose, subtitleOf("/v/Film.mkv", "/v/Film.1080p.srt"));
    try expectEqual(.unrelated, subtitleOf("/v/Film.mkv", "/v/English.srt"));
}

test "a file's kind is its ending, in any case" {
    try std.testing.expectEqual(Kind.video, kindOf("/v/Film.MKV"));
    try std.testing.expectEqual(Kind.audio, kindOf("a.flac"));
    try std.testing.expectEqual(Kind.subtitle, kindOf("Film.en.srt"));
    try std.testing.expectEqual(Kind.playlist, kindOf("list.m3u8"));
    try std.testing.expectEqual(Kind.other, kindOf("notes.txt"));
    try std.testing.expectEqual(Kind.other, kindOf("mkv"));
}

test "a link is called by the file it leads to, or by its address" {
    const cases = [_][2][]const u8{
        .{ "https://example.com/films/The%20General.mkv?key=1#t=5", "The%20General" },
        .{ "https://www.youtube.com/watch?v=abc", "youtube.com/watch?v=abc" },
        .{ "https://me:secret@example.com/live/index.m3u8", "example.com/live/index.m3u8" },
        .{ "https://example.com/", "example.com" },
        .{ "rtsp://camera", "camera" },
        .{ "https://example.com/?file=a@b.mkv", "example.com/?file=a@b.mkv" },
        .{ "https://", "" },
    };
    for (cases) |case| try std.testing.expectEqualStrings(case[1], title(case[0]));
}

test "a title keeps dots that are part of the name" {
    try std.testing.expectEqualStrings("Film.2024.1080p", title("/v/Film.2024.1080p.mkv"));
    try std.testing.expectEqualStrings("Vol. 2", title("/v/Vol. 2"));
}

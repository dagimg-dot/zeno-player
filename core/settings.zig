const std = @import("std");
const toml = @import("toml.zig");
const language = @import("tracks/language.zig");
const SubtitleStyle = @import("tracks/SubtitleStyle.zig");
const Text = @import("text.zig").Text;
const Timer = @import("playback/Timer.zig");

pub const Appearance = enum { system, light, dark };

/// A theme's file name without .toml.
pub const ThemeId = Text(64);
/// A language's code as files carry it, such as "eng" or "pt-BR"; "" for none.
pub const Language = Text(16);

/// What a shell is given; "" for none.
pub const Command = Text(200);

pub const Settings = struct {
    appearance: Appearance = .dark,
    dark_theme: ThemeId = .init("graphite-dark"),
    light_theme: ThemeId = .init("graphite-light"),
    /// Percent of full volume, 0 to 100.
    volume: u8 = 100,
    subtitles: SubtitleStyle = .default,
    subtitle_language: Language = .{},
    audio_language: Language = .{},
    /// What was last set. Whether it runs is never kept.
    timer: Timer.Plan = .{},
    /// Run in place of asking the system.
    sleep_command: Command = .{},
    shut_down_command: Command = .{},

    /// Settings from a file's text. Anything missing or unreadable keeps its default.
    pub fn parse(scratch: std.mem.Allocator, text: []const u8) Settings {
        var s: Settings = .{};
        var problem: toml.Problem = .{};
        const entries = toml.parse(scratch, text, &problem) catch return s;
        if (toml.getString(entries, "appearance.mode")) |v| s.appearance = std.meta.stringToEnum(Appearance, v) orelse s.appearance;
        if (toml.getString(entries, "appearance.dark_theme")) |v| if (validId(v)) s.dark_theme.set(v);
        if (toml.getString(entries, "appearance.light_theme")) |v| if (validId(v)) s.light_theme.set(v);
        s.volume = whole(entries, "sound.volume", 0, 100) orelse s.volume;
        const look = &s.subtitles;
        look.size = whole(entries, "subtitles.size", SubtitleStyle.min_size, SubtitleStyle.max_size) orelse look.size;
        look.position = whole(entries, "subtitles.position", 0, 100) orelse look.position;
        if (toml.getString(entries, "subtitles.color")) |v| look.color = SubtitleStyle.Color.parse(v) orelse look.color;
        if (toml.getString(entries, "subtitles.font")) |v| look.font = std.meta.stringToEnum(SubtitleStyle.Font, v) orelse look.font;
        if (toml.getString(entries, "subtitles.edge")) |v| look.edge = std.meta.stringToEnum(SubtitleStyle.Edge, v) orelse look.edge;
        look.bold = boolean(entries, "subtitles.bold") orelse look.bold;
        look.restyle = boolean(entries, "subtitles.restyle_ass") orelse look.restyle;
        if (toml.getString(entries, "languages.subtitles")) |v| if (language.isCode(v)) s.subtitle_language.set(v);
        if (toml.getString(entries, "languages.audio")) |v| if (language.isCode(v)) s.audio_language.set(v);
        if (toml.getString(entries, "timer.when")) |v| s.timer.when = std.meta.stringToEnum(Timer.When, v) orelse s.timer.when;
        s.timer.minutes = whole(entries, "timer.minutes", Timer.least_minutes, Timer.most_minutes) orelse s.timer.minutes;
        if (toml.getString(entries, "timer.action")) |v| s.timer.action = std.meta.stringToEnum(Timer.Action, v) orelse s.timer.action;
        // One cut short could do something else.
        if (toml.getString(entries, "timer.sleep_command")) |v| if (v.len <= s.sleep_command.buf.len) s.sleep_command.set(v);
        if (toml.getString(entries, "timer.shut_down_command")) |v| if (v.len <= s.shut_down_command.buf.len) s.shut_down_command.set(v);
        return s;
    }

    pub fn write(s: *const Settings, out: *std.Io.Writer) std.Io.Writer.Error!void {
        try out.print(
            \\# Zeno Player settings, written by Zeno. Edit while Zeno is closed; comments and unknown keys are not kept.
            \\
            \\[appearance]
            \\mode = "{t}"
            \\dark_theme = "{s}"
            \\light_theme = "{s}"
            \\
            \\[sound]
            \\volume = {d}
            \\
            \\[subtitles]
            \\size = {d}
            \\position = {d}
            \\color = "{f}"
            \\font = "{t}"
            \\edge = "{t}"
            \\bold = {}
            \\restyle_ass = {}
            \\
            \\[languages]
            \\subtitles = "{s}"
            \\audio = "{s}"
            \\
            \\[timer]
            \\when = "{t}"
            \\minutes = {d}
            \\action = "{t}"
            \\sleep_command = {f}
            \\shut_down_command = {f}
            \\
        , .{
            s.appearance,                           s.dark_theme.slice(),                       s.light_theme.slice(), s.volume,
            s.subtitles.size,                       s.subtitles.position,                       s.subtitles.color,     s.subtitles.font,
            s.subtitles.edge,                       s.subtitles.bold,                           s.subtitles.restyle,   s.subtitle_language.slice(),
            s.audio_language.slice(),               s.timer.when,                               s.timer.minutes,       s.timer.action,
            toml.inQuotes(s.sleep_command.slice()), toml.inQuotes(s.shut_down_command.slice()),
        });
    }
};

fn whole(entries: []const toml.Entry, path: []const u8, least: u8, most: u8) ?u8 {
    return switch (toml.get(entries, path) orelse return null) {
        .number => |n| if (n >= @as(f64, @floatFromInt(least)) and n <= @as(f64, @floatFromInt(most))) @intFromFloat(n) else null,
        else => null,
    };
}

fn boolean(entries: []const toml.Entry, path: []const u8) ?bool {
    return switch (toml.get(entries, path) orelse return null) {
        .boolean => |b| b,
        else => null,
    };
}

/// A theme id is a file name: letters, digits, - and _.
pub fn validId(id: []const u8) bool {
    if (id.len == 0 or id.len > 64) return false;
    for (id) |ch| if (!(std.ascii.isAlphanumeric(ch) or ch == '-' or ch == '_')) return false;
    return true;
}

test "settings round-trip through their file" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const s: Settings = .{ .appearance = .light, .dark_theme = .init("nord"), .light_theme = .init("nord-light"), .volume = 35, .subtitles = .{
        .size = 140,
        .position = 80,
        .color = SubtitleStyle.palette[2].color,
        .font = .serif,
        .bold = true,
        .edge = .box,
        .restyle = true,
    }, .subtitle_language = .init("amh"), .audio_language = .init("pt-BR"), .timer = .{ .when = .playlist, .minutes = 45, .action = .shut_down }, .sleep_command = .init("notify \"Good night\" && systemctl hibernate") };
    var buf: [2048]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try s.write(&w);
    const back = Settings.parse(arena.allocator(), w.buffered());
    try std.testing.expectEqual(Appearance.light, back.appearance);
    try std.testing.expectEqualStrings("nord", back.dark_theme.slice());
    try std.testing.expectEqualStrings("nord-light", back.light_theme.slice());
    try std.testing.expectEqual(35, back.volume);
    try std.testing.expectEqual(s.subtitles, back.subtitles);
    try std.testing.expectEqualStrings("amh", back.subtitle_language.slice());
    try std.testing.expectEqualStrings("pt-BR", back.audio_language.slice());
    try std.testing.expectEqual(s.timer, back.timer);
    try std.testing.expectEqualStrings(s.sleep_command.slice(), back.sleep_command.slice());
    try std.testing.expectEqualStrings("", back.shut_down_command.slice());
}

test "a broken or strange file keeps the defaults it can't read" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const s = Settings.parse(arena.allocator(),
        \\[appearance]
        \\mode = "sepia"
        \\dark_theme = "../../etc/passwd"
        \\[sound]
        \\volume = 900
        \\[subtitles]
        \\size = 5
        \\color = "red"
        \\edge = 3
        \\bold = "yes"
        \\[languages]
        \\subtitles = "en-,sid=no"
        \\[timer]
        \\when = "tomorrow"
        \\minutes = 1
        \\action = "format"
    );
    try std.testing.expectEqual(Appearance.dark, s.appearance);
    try std.testing.expectEqualStrings("graphite-dark", s.dark_theme.slice());
    try std.testing.expectEqual(100, s.volume);
    try std.testing.expectEqual(SubtitleStyle.default, s.subtitles);
    try std.testing.expectEqualStrings("", s.subtitle_language.slice());
    try std.testing.expectEqual(Timer.Plan{}, s.timer);
    const long = try std.fmt.allocPrint(arena.allocator(), "[timer]\nsleep_command = \"{s}\"", .{@as([201]u8, @splat('x'))});
    try std.testing.expectEqualStrings("", Settings.parse(arena.allocator(), long).sleep_command.slice());
    try std.testing.expectEqual(100, Settings.parse(arena.allocator(), "[sound\nvolume = 5").volume);
}

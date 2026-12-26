const std = @import("std");
const mpv = @import("zeno-mpv");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const zeno_ui = @import("zeno-ui");
const Player = @import("zeno-player").Player;
const Screen = @import("zeno-screen").Screen;
const app = @import("zeno-app");
const views = @import("zeno-views");

/// The app without a window: a real, silent mpv, the real state and views,
/// and a tester that draws them offscreen.
const Fixture = @This();

/// Two audio tracks, two subtitles inside it, and one beside it.
pub const clip = "src/tests/fixtures/clip.mkv";
/// 200 seconds, with chapters at 0, 60 and 130: Opening, The middle, Credits.
pub const long = "src/tests/fixtures/long.mkv";
pub const song = "src/tests/fixtures/song.mp3";
pub const subtitle = "src/tests/fixtures/clip.fr.srt";

const Key = std.meta.Child(@FieldType(@FieldType(nanoui.ui.Context, "input"), "key"));

player: Player,
screen: Screen,
state: app.State,
t: nanoui.ui.Tester,
/// The settings window, drawn whether it is open or not.
settings: nanoui.ui.Tester,
/// Takes the video's pictures, when `watch` was called.
drawing: ?mpv.Drawing,

/// Once for all tests: there is room for only so many.
var has_font = false;

/// `f` must stay where it is until `deinit`.
pub fn init(f: *Fixture, width: f32, height: f32) !void {
    return f.initAt(width, height, null);
}

/// With somewhere to save settings and positions.
pub fn initAt(f: *Fixture, width: f32, height: f32, folders: ?system.Folders) !void {
    if (!has_font) try std.testing.expect(zeno_ui.fonts.register());
    has_font = true;
    f.drawing = null;
    f.screen = .{};
    f.player = try .init(std.testing.allocator, .{ .silent = true, .hwdec = "no" });
    errdefer f.player.deinit();
    f.state.init(std.testing.allocator, std.testing.io, &f.player, &f.screen, folders);
    errdefer f.state.deinit();
    // Events are read by `wait`, not by a main loop.
    f.player.listener = f.state.listener();
    try f.t.init(std.testing.allocator, .init(&f.state, views.window), .{ .width = width, .height = height, .scale = 1.5, .theme = f.state.look.firstTheme() });
    errdefer f.t.deinit();
    try f.openSettings();
}

/// Once at the start, and again after `settings.deinit`.
pub fn openSettings(f: *Fixture) !void {
    try f.settings.init(std.testing.allocator, .init(&f.state, views.settings_window), .{ .width = app.SettingsWindow.width, .height = app.SettingsWindow.height, .scale = 1.5, .theme = f.state.look.firstTheme() });
}

pub fn deinit(f: *Fixture) void {
    f.settings.deinit();
    f.t.deinit();
    f.state.deinit();
    if (f.drawing) |drawing| drawing.deinit();
    f.player.deinit();
}

/// Gives mpv somewhere to show video, so that there are pictures to step
/// through and save. Before anything is opened.
pub fn watch(f: *Fixture) !void {
    f.drawing = try .software(f.player.client);
}

fn takePicture(f: *Fixture) !void {
    const drawing = f.drawing orelse return;
    if (!drawing.due()) return;
    var pixels: [64 * 36 * 4]u8 align(64) = undefined;
    if (!drawing.drawPixels(.{ .width = 64, .height = 36, .bytes = &pixels })) return error.CannotDraw;
}

/// Measures and draws both windows with the theme their views set, as real
/// ones do for themselves.
pub fn dress(f: *Fixture) void {
    for ([_]*nanoui.ui.Tester{ &f.t, &f.settings }) |t| {
        t.frame();
        t.theme = t.ctx.theme_chosen.?;
        t.settle(0.3);
    }
}

/// Whether the list of installed fonts was read.
pub fn fontsKnown(f: *Fixture) bool {
    return f.state.installed_fonts.known.load(.acquire);
}

/// A key in the settings window, as a window on Wayland gives it: only these
/// are first offered as shortcuts.
pub fn pressInSettings(f: *Fixture, key: Key) void {
    const Shortcut = nanoui.ui.Shortcut;
    const code: ?u21 = switch (key) {
        .up => Shortcut.up,
        .down => Shortcut.down,
        .escape => Shortcut.escape,
        else => null,
    };
    if (code) |x| if (f.settings.shortcut(.{ .key = x })) return;
    f.settings.key(key);
}

/// Picks `wanted` from the list that opens where `now` stands.
pub fn pickInSettings(f: *Fixture, now_picked: []const u8, wanted: []const u8) !void {
    try f.settings.clickText(now_picked);
    f.settings.settle(0.5);
    try f.settings.clickText(wanted);
    f.settings.settle(0.5);
}

pub fn typeShifted(f: *Fixture, text: []const u8) void {
    f.t.ctx.input.shift = true;
    f.t.typeText(text);
    f.t.ctx.input.shift = false;
}

/// Waits for mpv's own `option` to read `want`: commands are carried out in
/// order, a little after they are sent.
pub fn expectOption(f: *Fixture, option: [:0]const u8, want: []const u8) !void {
    var buf: [64]u8 = undefined;
    for (0..200) |_| {
        if (std.mem.eql(u8, f.player.client.text(option, &buf), want)) return;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try std.testing.expectEqualStrings(want, f.player.client.text(option, &buf));
}

/// Reads mpv's news, and what drives have answered, and draws until `done`.
pub fn wait(f: *Fixture, comptime done: fn (f: *Fixture) bool) !void {
    // A busy machine is slow, not wrong.
    const until = now() + 15;
    while (now() < until) {
        f.player.drain();
        f.state.queue.take();
        try f.takePicture();
        if (done(f)) return f.t.settle(0.5);
        f.t.frame();
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.NeverHappened;
}

pub fn now() f64 {
    return system.clock.now(std.testing.io);
}

pub fn opened(f: *Fixture) bool {
    return playing(f) and f.player.tracks.len > 0;
}

/// For files without the tracks `opened` looks for.
pub fn playing(f: *Fixture) bool {
    // While it loads mpv may know its length, and still refuse to seek.
    return f.player.duration > 0 and f.player.open and !f.player.loading;
}

/// Writes what is drawn to `$ZENO_SHOTS/name.png`, when that is set.
pub fn shoot(f: *Fixture, name: []const u8) !void {
    return save(&f.t, name);
}

pub fn shootSettings(f: *Fixture, name: []const u8) !void {
    return save(&f.settings, name);
}

fn save(t: *nanoui.ui.Tester, name: []const u8) !void {
    const dir = system.env.get("ZENO_SHOTS") orelse return;
    var buf: [512]u8 = undefined;
    try t.screenshot(try std.fmt.bufPrint(&buf, "{s}/{s}.png", .{ dir, name }));
}

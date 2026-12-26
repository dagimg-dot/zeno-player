const std = @import("std");
const core = @import("zeno-core");
const player_layer = @import("zeno-player");
const screen_layer = @import("zeno-screen");
const system = @import("zeno-system");
const zeno_ui = @import("zeno-ui");
const About = @import("About.zig");
const Activity = @import("Activity.zig");
const Look = @import("Look.zig");
const Memory = @import("Memory.zig");
const Notices = @import("Notices.zig");
const Overlay = @import("Overlay.zig");
const Picker = @import("Picker.zig");
const Playback = @import("Playback.zig");
const Queue = @import("Queue.zig");
const SettingsWindow = @import("SettingsWindow.zig");
const Timer = @import("Timer.zig");
const Tracks = @import("Tracks.zig");
const desktop = @import("desktop.zig");

const Player = player_layer.Player;
const Screen = screen_layer.Screen;

/// The parts of the app, each knowing only those above it here, and how the
/// player's news reaches them.
const State = @This();

player: *Player,
screen: *Screen,
notices: Notices,
memory: Memory,
look: Look,
activity: Activity,
tracks: Tracks,
playback: Playback,
queue: Queue,
timer: Timer,
picker: Picker,
overlay: Overlay,
settings_window: SettingsWindow,
about: About,
installed_fonts: zeno_ui.InstalledFonts,
script_fonts: zeno_ui.ScriptFonts,
/// Null until `listen`, and where the desktop has no such thing.
remote: ?*system.Remote,
frames: u64,

/// `s` must stay where it is until `deinit`. Without `folders` nothing is
/// saved.
pub fn init(s: *State, gpa: std.mem.Allocator, io: std.Io, player: *Player, screen: *Screen, folders: ?system.Folders) void {
    s.player = player;
    s.screen = screen;
    s.notices = .init(gpa, screen);
    s.memory = .init(gpa, io, &s.notices, folders);
    s.look = .init(gpa, screen, &s.memory);
    s.activity = .{ .io = io };
    s.tracks = .{ .gpa = gpa, .player = player, .notices = &s.notices, .memory = &s.memory };
    s.playback = .{
        .gpa = gpa,
        .io = io,
        .player = player,
        .notices = &s.notices,
        .memory = &s.memory,
        .tracks = &s.tracks,
        .activity = &s.activity,
        .previews = .init(gpa, io),
    };
    s.queue = .{
        .gpa = gpa,
        .io = io,
        .notices = &s.notices,
        .memory = &s.memory,
        .tracks = &s.tracks,
        .playback = &s.playback,
        .opened = .of(s, fileOpened),
        .over = .of(s, playlistOver),
        .playlist = .init(gpa),
        .thumbnails = .init(gpa, io),
    };
    s.timer = .{ .gpa = gpa, .io = io, .screen = screen, .notices = &s.notices, .memory = &s.memory, .player = player, .save = .of(s, close) };
    s.timer.init();
    s.picker = .{ .gpa = gpa, .notices = &s.notices, .tracks = &s.tracks, .queue = &s.queue };
    s.overlay = .{};
    s.settings_window = .{ .screen = screen, .look = &s.look, .notices = &s.notices, .player = player };
    s.about = .init(&s.notices, player);
    s.installed_fonts = .init(gpa);
    s.script_fonts = .{ .installed = &s.installed_fonts };
    s.remote = null;
    s.frames = 0;

    player.setVolume(@floatFromInt(s.memory.settings.volume));
    player.setSubtitleStyle(s.memory.settings.subtitles);
}

pub fn deinit(s: *State) void {
    if (s.remote) |remote| remote.end();
    s.installed_fonts.deinit();
    s.settings_window.deinit();
    s.timer.deinit();
    s.queue.deinit();
    s.playback.deinit();
    s.look.deinit();
    s.memory.deinit();
    s.notices.deinit();
}

/// Early, so that the first window can be written in the font chosen.
pub fn findFonts(s: *State) void {
    s.installed_fonts.ready = screen_layer.onMain(s.screen, Screen.redrawAll);
    s.installed_fonts.start();
}

pub fn listen(s: *State) void {
    s.player.listen(s.listener(), screen_layer.onMain(s.player, Player.drain));
    s.screen.onSeenAgain(.of(&s.playback, Playback.attend));
    s.playback.previews.ready = screen_layer.onMain(s.screen, Screen.redraw);
    s.queue.thumbnails.ready = s.playback.previews.ready;
    s.queue.found = screen_layer.onMain(&s.queue, Queue.take);
    s.timer.computer = .{ .obey = system.power.obey, .heard = screen_layer.onMain(&s.timer, Timer.hear) };
    s.remote = system.Remote.start(s.queue.gpa, s.queue.io, desktop.media_types, screen_layer.onMain(s, desktop.obey)) catch |e| none: {
        std.log.warn("media keys: {t}", .{e});
        break :none null;
    };
}

pub fn listener(s: *State) Player.Listener {
    return .{ .ctx = s, .changed = onChanged, .finished = onFinished, .named = onNamed, .picture_saved = onPictureSaved, .subtitles_refused = onSubtitlesRefused };
}

fn onChanged(ctx: *anyopaque) void {
    const s: *State = @ptrCast(@alignCast(ctx));
    if (s.player.duration > 0) s.queue.failures = 0;
    s.screen.keepAwake(s.player.open and !s.player.paused);
    s.playback.rememberSometimes();
    s.playback.attend();
    desktop.tell(s);
    // mpv tells the time for every picture; the window follows only what shows.
    if (s.activity.shows(s.player)) s.screen.redraw();
}

fn onFinished(ctx: *anyopaque, how: Player.Finish) void {
    const s: *State = @ptrCast(@alignCast(ctx));
    switch (how) {
        .ended => if (!s.timer.ended(s.queue.isAtLast())) s.queue.goOn(),
        .lost => s.playback.fetchAgain(),
        .gave_up => {
            s.notices.warnUntilSeen("The connection was lost", "Play it to try again.");
            // Nobody may be there to do that, and the computer is to sleep.
            s.playlistOver();
        },
        .failed => |why| {
            s.queue.failed(why);
            if (!s.player.open and s.queue.waiting == .no) s.playlistOver();
        },
    }
}

fn onNamed(ctx: *anyopaque, name: []const u8) void {
    const s: *State = @ptrCast(@alignCast(ctx));
    if (!s.queue.named(name)) return;
    s.screen.setTitle(s.queue.title());
    s.notices.say("{s}", .{s.queue.title()});
}

fn playlistOver(s: *State) void {
    _ = s.timer.ended(true);
}

fn onPictureSaved(ctx: *anyopaque, saved: bool) void {
    const s: *State = @ptrCast(@alignCast(ctx));
    s.playback.pictureSaved(saved);
}

fn onSubtitlesRefused(ctx: *anyopaque) void {
    const s: *State = @ptrCast(@alignCast(ctx));
    s.notices.warn("Couldn't add the subtitles", "The file can't be read, or has no subtitles in it.");
}

fn fileOpened(s: *State) void {
    s.overlay.fileOpened();
    s.screen.setTitle(s.queue.title());
    s.screen.redraw();
}

/// Saves what would be lost with the app.
pub fn close(s: *State) void {
    // The window is gone by now, and what follows may have news for it.
    s.screen.detach();
    s.playback.remember();
    if (s.queue.playlist.paths.items.len > 0) s.memory.saveSession(&s.queue.playlist);
    // A disk that doesn't answer would hold up the settings too.
    if (s.memory.finish()) s.memory.saveSettings();
}

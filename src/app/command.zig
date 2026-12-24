const std = @import("std");
const State = @import("State.zig");

const volume_step = 5;
const seek_seconds = 5;

/// What a person can do from the keyboard, the right-click menu or a button:
/// its name, its key and what it does, once for all three.
pub const Command = enum {
    play,
    next,
    previous,
    back,
    forward,
    start,
    next_chapter,
    previous_chapter,
    slower,
    faster,
    usual_speed,
    frame_back,
    frame_forward,
    loop_begin,
    loop_end,
    loop_clear,
    volume_up,
    volume_down,
    mute,
    next_subtitles,
    subtitles_sooner,
    subtitles_later,
    subtitles_on_time,
    next_audio,
    save_picture,
    full_screen,
    lock,
    playlist,
    subtitle_settings,
    picture_settings,
    themes,
    open_files,
    add_subtitles,
    quit,

    pub fn key(command: Command) []const u8 {
        return switch (command) {
            .play => "Space",
            .next => "N",
            .previous => "P",
            .back => "Left",
            .forward => "Right",
            .start => "Home",
            .next_chapter => "Shift N",
            .previous_chapter => "Shift P",
            .slower => "X",
            .faster => "C",
            .usual_speed => "Z",
            .frame_back => "D",
            .frame_forward => "E",
            .loop_begin => "[",
            .loop_end => "]",
            .loop_clear => "\\",
            .volume_up => "Up",
            .volume_down => "Down",
            .mute => "M",
            .next_subtitles => "S",
            .subtitles_sooner => ",",
            .subtitles_later => ".",
            .subtitles_on_time => "/",
            .next_audio => "A",
            .save_picture => "K",
            .full_screen => "F",
            .lock => "Shift L",
            .playlist => "L",
            .subtitle_settings => "U",
            .picture_settings => "I",
            .themes => "T",
            .open_files => "O",
            .add_subtitles => "",
            .quit => "Q",
        };
    }

    /// The one for a key, by its name or its character. By the Shift key, not
    /// the letter's case, which Caps Lock turns too.
    pub fn forKey(name: []const u8, shift: bool) ?Command {
        for (std.enums.values(Command)) |command| {
            const plain = std.mem.cutPrefix(u8, command.key(), "Shift ");
            if (shift == (plain != null) and std.ascii.eqlIgnoreCase(plain orelse command.key(), name)) return command;
        }
        return if (shift) forKey(name, false) else null;
    }

    pub fn label(command: Command, s: *const State) []const u8 {
        return switch (command) {
            .play => if (s.player.open and !s.player.paused) "Pause" else "Play",
            .next => "Next",
            .previous => "Previous",
            .back => "Back",
            .forward => "Forward",
            .start => "Back to the start",
            .next_chapter => "Next chapter",
            .previous_chapter => "Previous chapter",
            .slower => "Slower",
            .faster => "Faster",
            .usual_speed => "Normal speed",
            .frame_back => "Previous frame",
            .frame_forward => "Next frame",
            .loop_begin => "Repeat from here",
            .loop_end => "Repeat up to here",
            .loop_clear => "Stop repeating",
            .volume_up => "Louder",
            .volume_down => "Quieter",
            .mute => if (s.player.muted) "Unmute" else "Mute",
            .next_subtitles => "Subtitles",
            .subtitles_sooner => "Show subtitles sooner",
            .subtitles_later => "Show subtitles later",
            .subtitles_on_time => "Show subtitles on time",
            .next_audio => "Audio track",
            .save_picture => "Save this picture",
            .full_screen => if (s.screen.isFullScreen()) "Leave full screen" else "Full screen",
            .lock => if (s.overlay.locked) "Unlock" else "Lock controls",
            .playlist => "Playlist",
            .subtitle_settings => "Subtitle settings",
            .picture_settings => "Picture",
            .themes => "Themes",
            .open_files => "Open files…",
            .add_subtitles => "Add subtitle file…",
            .quit => "Quit",
        };
    }

    pub fn available(command: Command, s: *const State) bool {
        return switch (command) {
            .play => s.queue.canPlay(),
            .next => s.queue.playlist.next() != null,
            .previous => s.queue.playlist.previous() != null,
            .next_chapter, .previous_chapter => s.player.chapters.len > 0,
            .loop_clear => s.player.loop.from != null,
            .back,
            .forward,
            .start,
            .frame_back,
            .frame_forward,
            .loop_begin,
            .loop_end,
            .subtitles_sooner,
            .subtitles_later,
            .subtitles_on_time,
            .save_picture,
            .lock,
            .add_subtitles,
            => s.player.open,
            else => true,
        };
    }

    pub fn run(command: Command, s: *State) void {
        if (command != .lock and held(s)) return;
        const p = s.player;
        switch (command) {
            .play => s.queue.togglePause(),
            .next => s.queue.next(),
            .previous => s.queue.previous(),
            .back => s.playback.seekBy(-seek_seconds),
            .forward => s.playback.seekBy(seek_seconds),
            .start => s.playback.goTo(0),
            .next_chapter => s.playback.nextChapter(),
            .previous_chapter => s.playback.previousChapter(),
            .slower => s.playback.setSpeed(p.speed.faster(-1)),
            .faster => s.playback.setSpeed(p.speed.faster(1)),
            .usual_speed => s.playback.setSpeed(.usual),
            .frame_back => s.playback.step(.back),
            .frame_forward => s.playback.step(.forward),
            .loop_begin => s.playback.beginLoop(),
            .loop_end => s.playback.endLoop(),
            .loop_clear => s.playback.clearLoop(),
            .volume_up => s.playback.setVolume(p.volume + volume_step),
            .volume_down => s.playback.setVolume(p.volume - volume_step),
            .mute => s.playback.toggleMute(),
            .next_subtitles => s.tracks.cycle(.subtitle),
            .subtitles_sooner => s.tracks.delaySubtitles(-1),
            .subtitles_later => s.tracks.delaySubtitles(1),
            .subtitles_on_time => s.tracks.delaySubtitles(-p.subtitle_delay),
            .next_audio => s.tracks.cycle(.audio),
            .save_picture => s.playback.savePicture(),
            .full_screen => s.screen.setFullScreen(!s.screen.isFullScreen()),
            .lock => toggleLock(s),
            .playlist => s.overlay.togglePanel(.playlist),
            .subtitle_settings => s.overlay.togglePanel(.subtitles),
            .picture_settings => s.overlay.togglePanel(.picture),
            .themes => s.overlay.togglePanel(.themes),
            .open_files => s.picker.show(.open_files),
            .add_subtitles => s.picker.show(.add_subtitles),
            .quit => s.overlay.closing = true,
        }
    }

    fn toggleLock(s: *State) void {
        if (s.overlay.locked) {
            s.overlay.locked = false;
            s.activity.stir();
            s.notices.say("Unlocked", .{});
        } else if (s.player.open) {
            s.overlay.lock();
            _ = held(s);
        }
    }

    /// Whether the lock stops what a person is trying; if so it says how to
    /// open it.
    pub fn held(s: *State) bool {
        if (!s.overlay.locked) return false;
        s.notices.say("Locked. {s} unlocks", .{Command.key(.lock)});
        return true;
    }
};

test "a key is known by its character or name, and Shift only where it matters" {
    const expectEqual = std.testing.expectEqual;
    try expectEqual(.next, Command.forKey("n", false));
    try expectEqual(.next, Command.forKey("N", false));
    try expectEqual(.next_chapter, Command.forKey("N", true));
    try expectEqual(.faster, Command.forKey("C", true));
    try expectEqual(.back, Command.forKey("left", false));
    try expectEqual(.play, Command.forKey("Space", false));
    try expectEqual(.subtitles_on_time, Command.forKey("/", false));
    try expectEqual(null, Command.forKey("7", false));
    try expectEqual(null, Command.forKey("escape", false));
}

test "no two commands share a key" {
    const all = std.enums.values(Command);
    for (all, 0..) |a, i| for (all[i + 1 ..]) |b| {
        if (a.key().len > 0) try std.testing.expect(!std.mem.eql(u8, a.key(), b.key()));
    };
}

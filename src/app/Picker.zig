const std = @import("std");
const core = @import("zeno-core");
const screen = @import("zeno-screen");
const system = @import("zeno-system");
const Notices = @import("Notices.zig");
const Queue = @import("Queue.zig");
const Tracks = @import("Tracks.zig");

const media = core.media;

const Picker = @This();

gpa: std.mem.Allocator,
notices: *Notices,
tracks: *Tracks,
queue: *Queue,
request: ?*system.picker.Request = null,
purpose: Purpose = .open_files,
/// The file that was open when it was asked for.
file: u32 = 0,

pub const Purpose = enum {
    open_files,
    add_files,
    add_subtitles,
    save_playlist,

    fn options(purpose: Purpose) system.picker.Options {
        const playable: system.picker.Options.Filter = .{
            .name = "Videos, music and playlists",
            .extensions = &(media.video_extensions ++ media.audio_extensions ++ media.playlist_extensions),
        };
        return switch (purpose) {
            .open_files => .{ .title = "Open files", .filter = playable },
            .add_files => .{ .title = "Add to playlist", .filter = playable },
            .add_subtitles => .{ .title = "Add subtitles", .filter = .{ .name = "Subtitles", .extensions = &media.subtitle_extensions } },
            .save_playlist => .{ .title = "Save playlist", .mode = .{ .save = "Playlist.m3u8" } },
        };
    }
};

pub fn show(p: *Picker, purpose: Purpose) void {
    if (p.request != null) return;
    p.request = system.picker.Request.create(p.gpa, purpose.options(), screen.onMain(p, answer)) catch |e|
        return p.notices.warn("Couldn't open the file picker", @errorName(e));
    p.purpose = purpose;
    p.file = p.queue.files_opened;
}

/// On the main thread, once `request` has what was picked.
pub fn answer(p: *Picker) void {
    const r = p.request.?;
    p.request = null;
    defer r.destroy();
    if (r.failed) |why| return p.notices.warn("Couldn't open the file picker", switch (why) {
        .no_library => "It needs libsystemd, elogind or basu. Files can still be dropped here.",
        .no_answer => "The desktop's file chooser didn't answer.",
    });
    if (r.paths.len == 0) return;

    switch (p.purpose) {
        .open_files => p.queue.open(r.paths, .replace),
        .add_files => p.queue.open(r.paths, .add),
        .add_subtitles => p.addSubtitles(r.paths),
        .save_playlist => p.queue.save(r.paths[0]),
    }
    p.notices.screen.redraw();
}

fn addSubtitles(p: *Picker, paths: []const []const u8) void {
    if (p.file != p.queue.files_opened) return p.notices.warn("The subtitles weren't added", "Another file began to play in the meantime.");
    p.tracks.addSubtitles(paths);
}

const File = @import("Client.zig").File;
const lists = @import("lists.zig");

/// What mpv tells of. Whatever it points to lasts until the next is asked for.
pub const Event = union(enum) {
    time: f64,
    duration: f64,
    volume: f64,
    paused: bool,
    muted: bool,
    /// The end was reached and the last picture is held.
    ended: bool,
    tracks: lists.Tracks,
    chapters: lists.Chapters,
    width: i64,
    /// Whether a subtitle is on the picture, be it text or a picture itself.
    subtitled: bool,

    /// What is told from here on is of this file, though the last one's end
    /// may still be said to be reached.
    opening: File,
    loaded,
    /// The picture asked for by opening a file or by a seek is there.
    arrived,
    picture_saved: bool,
    /// One of those added to this file can't be read.
    subtitles_refused: File,
    failed: []const u8,
};

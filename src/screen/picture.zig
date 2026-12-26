/// What the screen shows of the video.
pub const Picture = enum {
    /// What mpv has, which is black when it has none.
    current,
    /// The last one, whatever becomes of mpv's.
    last,
    /// The last one, until mpv has a new one.
    next,
};

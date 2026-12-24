/// Why there is no video. The rest of the window works, and the sound plays.
pub const Trouble = enum {
    /// Nothing is written for this system yet.
    system,
    /// The desktop's compositor can't lay a video under a window.
    desktop,
    /// No graphics card does what is needed.
    graphics,
};

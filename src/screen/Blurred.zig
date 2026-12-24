const nanoui = @import("nanoui");

/// A part of the video blurred behind something drawn over it.
const Blurred = @This();

/// The brightest it gets, so that white text reads over snow; for dark text,
/// the darkest is as far from white.
pub const brightest = 0.3;

/// In points.
at: nanoui.ui.Rect,
/// Of its corners, in points.
radius: f32,
/// 0 leaves the picture as it is, 1 is all blurred.
strength: f32,
/// For dark text over it, not white.
light: bool = false,

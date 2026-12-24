const Adjustments = @This();

/// Width to height, when the file has it wrong.
pub const Shape = enum { own, wide, classic, cinema };
/// Clockwise, for a video filmed on its side.
pub const Turn = enum { none, right, half, left };

pub const max_zoom = 300;

shape: Shape = .own,
turn: Turn = .none,
fill: bool = false,
/// Percent of the size it would have.
zoom: u16 = 100,
brightness: i8 = 0,
contrast: i8 = 0,
saturation: i8 = 0,

pub const default: Adjustments = .{};

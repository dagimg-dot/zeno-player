const Stats = @This();

/// Of the video as drawn, in pixels.
width: u32 = 0,
height: u32 = 0,
drawn: u64 = 0,
/// Times there was no buffer left to draw into.
starved: u64 = 0,
shown: u64 = 0,
/// Replaced by the next before they reached the screen.
discarded: u64 = 0,
zero_copy: u64 = 0,
/// Between pictures on screen, in seconds.
longest_gap: f64 = 0,

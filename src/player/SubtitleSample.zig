const std = @import("std");

/// When a sample stands in for subtitles, so that a look can be chosen while
/// there is none to see.
const SubtitleSample = @This();

wanted: bool = false,
shown: bool = false,
/// A subtitle of the file's is on the picture.
real: bool = false,
/// When the last of those went, in seconds of the file.
gone: f64 = -std.math.inf(f64),

/// Between two lines of talk it would only flash.
const pause_in_talk = 2;

pub fn due(s: SubtitleSample, time: f64, paused: bool) bool {
    if (!s.wanted or s.real) return false;
    return s.shown or paused or time < s.gone or time >= s.gone + pause_in_talk;
}

test "a sample shows when wanted, but not over a real subtitle or between two of them" {
    const expect = std.testing.expect;
    var s: SubtitleSample = .{};
    try expect(!s.due(5, true));
    s.wanted = true;
    try expect(s.due(0, false));
    s.real = true;
    try expect(!s.due(5, true));

    s.real = false;
    s.gone = 5;
    try expect(!s.due(5.5, false));
    try expect(s.due(5.5, true));
    try expect(s.due(7, false));
    // Gone back to before it.
    try expect(s.due(1, false));
    s.shown = true;
    try expect(s.due(5.5, false));
}

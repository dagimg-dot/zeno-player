const std = @import("std");

/// How well something fits what is looked for, the best last.
pub const Fit = enum(u8) {
    /// Only by its other words.
    by_other_words,
    /// Somewhere inside a word of its name.
    inside,
    /// At the start of a word of its name.
    word,
    /// At the start of its name.
    start,
    /// It is its name.
    whole,

    pub fn better(a: Fit, b: Fit) bool {
        return @backingInt(a) > @backingInt(b);
    }
};

/// Null when some word of `query` is in neither `name` nor `others`, words it
/// is also known by. Upper and lower case are the same.
pub fn fit(query: []const u8, name: []const u8, others: []const u8) ?Fit {
    if (std.ascii.eqlIgnoreCase(std.mem.trim(u8, query, " \t"), name)) return .whole;
    var worst: ?Fit = null;
    var words = std.mem.tokenizeAny(u8, query, " \t");
    while (words.next()) |word| {
        const how: Fit = if (std.ascii.startsWithIgnoreCase(name, word))
            .start
        else if (startsWord(name, word))
            .word
        else if (std.ascii.findIgnoreCase(name, word) != null)
            .inside
        else if (startsWord(others, word))
            .by_other_words
        else
            return null;
        if (worst == null or worst.?.better(how)) worst = how;
    }
    return worst;
}

fn startsWord(text: []const u8, word: []const u8) bool {
    var from: usize = 0;
    while (std.ascii.findIgnoreCasePos(text, from, word)) |at| : (from = at + 1) {
        if (at == 0 or !std.ascii.isAlphanumeric(text[at - 1])) return true;
    }
    return false;
}

test "a name is found by the start of any of its words, and by others it goes by" {
    const e = std.testing.expectEqual;
    try e(.start, fit("bri", "Brightness", "").?);
    try e(.whole, fit(" time", "Time", "").?);
    try e(.start, fit("time", "Timer", "").?);
    try e(.word, fit("WINDOW", "Fill the window", "").?);
    try e(.word, fit("fill win", "Fill the window", "").?);
    try e(.inside, fit("right", "Brightness", "").?);
    try e(.by_other_words, fit("color", "Colour", "color tint").?);
    try e(.by_other_words, fit("rose", "Rosé Pine", "rose-pine").?);
    try e(null, fit("lor", "Tint", "color"));
    try e(null, fit("fill zoom", "Fill the window", ""));
    try e(null, fit("  ", "Zoom", ""));
}

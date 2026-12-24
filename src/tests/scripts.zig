const std = @import("std");
const system = @import("zeno-system");
const Fixture = @import("Fixture.zig");
const expect = std.testing.expect;

/// Whether this machine has a font for Amharic at all.
fn hasEthiopic() bool {
    var catalog: system.fonts.Catalog = .read();
    defer catalog.deinit();
    var fonts = catalog.holding('አ');
    return fonts.next() != null;
}

fn fontsKnown(f: *Fixture) bool {
    return f.state.script_fonts.known.load(.acquire);
}

const names = [_][]const u8{ "/v/ድራማ ክፍል 1.mkv", "/v/የኢትዮጵያ ታሪክ 2.mkv", "/v/አዲስ አበባ ሙዚቃ.mkv", "/v/Café 日本語 фильм.mkv" };

test "names in Amharic are drawn in letters, not boxes" {
    if (!hasEthiopic()) return error.SkipZigTest;
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    try f.state.queue.playlist.append(&names);
    f.state.overlay.togglePanel(.playlist);
    f.t.frame();
    try f.wait(fontsKnown);
    try f.shoot("amharic");
    for (names) |name| try expect(f.t.hasText(std.fs.path.stem(name)));
    for ("ድራማክፍልየኢትዮጵያታሪክአዲስአበባሙዚቃ".*, 0..) |_, i| {
        const text = "ድራማክፍልየኢትዮጵያታሪክአዲስአበባሙዚቃ";
        if (i % 3 != 0) continue;
        const char = try std.unicode.utf8Decode(text[i..][0..3]);
        const face = f.t.text.db.found.get(char).? orelse return error.NoFont;
        try expect(f.t.text.db.load(face).?.glyphIndex(char) != 0);
    }
}

test "a name waits blank for its font, and never holds the window up" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    // Reads the list of installed fonts.
    f.t.frame();
    try f.state.queue.playlist.append(&names);
    // Characters no font has would be searched for the longest.
    try f.state.queue.playlist.append(&.{ "/v/\u{10ffff}\u{e123}\u{e124}\u{e125}.mkv", "/v/bad \xff\xfe name.mkv" });
    f.state.overlay.togglePanel(.playlist);
    const at = Fixture.now();
    f.t.frame();
    const first = Fixture.now() - at;
    try f.wait(fontsKnown);
    try expect(f.t.hasText("ድራማ ክፍል 1"));
    // Half a second in a debug build on a busy machine; it was over four.
    try expect(first < 0.5);
    // nanoui never looks by itself: it was told of every character.
    var chars = f.t.text.db.found.keyIterator();
    while (chars.next()) |char| try expect(f.state.script_fonts.told.contains(char.*));
}

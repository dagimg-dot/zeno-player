const std = @import("std");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const InstalledFonts = @import("InstalledFonts.zig");

const ui = nanoui.ui;

/// Fonts for the scripts Zeno's own lack, such as Ethiopic, Arabic or Chinese.
/// nanoui looks for one by reading font files until a character turns up,
/// while the window waits, and gives up after a few dozen. The system's
/// catalog knows what every font holds, and each character's font is given to
/// nanoui before it goes looking.
const ScriptFonts = @This();

installed: *InstalledFonts,

/// To be called before a view with fields. A field measures what is typed as it
/// takes it, and nanoui would then look for the letters itself, at length.
pub fn begin(f: *const ScriptFonts, c: *ui.Context) void {
    f.installed.start();
    _ = f.covers(c, c.input.chars);
    for (c.input.ops) |op| switch (op) {
        .insert => |text| _ = f.covers(c, text),
        .set_marked => |marked| _ = f.covers(c, marked.text),
        else => {},
    };
}

/// To be called once the view has made all its texts, before nanoui measures
/// them. A text whose font isn't known yet stays blank until it is.
pub fn prepare(f: *const ScriptFonts, c: *ui.Context) void {
    for (c.nodes.items) |*node| switch (node.content) {
        .text => |*text| if (!f.covers(c, text.str)) {
            text.str = "";
        },
        else => {},
    };
}

/// Whether `text` can be drawn now. To be asked for text that is drawn after
/// the view, such as a tooltip's.
pub fn covers(f: *const ScriptFonts, c: *ui.Context, text: []const u8) bool {
    if (!system.fonts.available) return true;
    var all = true;
    var i: usize = 0;
    while (i < text.len) {
        if (std.ascii.isAscii(text[i])) {
            i += 1;
            continue;
        }
        const n = @min(std.unicode.utf8ByteSequenceLength(text[i]) catch 1, text.len - i);
        const char = std.unicode.utf8Decode(text[i..][0..n]) catch std.unicode.replacement_character;
        if (!f.coversChar(c, char)) all = false;
        i += n;
    }
    return all;
}

fn coversChar(f: *const ScriptFonts, c: *ui.Context, char: u21) bool {
    // Every window has its own.
    const db = &c.text.db;
    if (db.found.contains(.{ .cp = char, .weight = 400 })) return true;
    if (db.family(c.theme.font.?, 400, false)) |face| if (db.load(face)) |own| if (own.glyphIndex(char) != 0) return true;
    if (!f.installed.known.load(.acquire)) {
        f.installed.start();
        return false;
    }
    // Null too: no font has it, and nanoui need not look for itself. Without
    // the memory to note it, it is looked up again.
    // Zeno brings its own font, for which nanoui no longer reads the system's.
    db.scan();
    const face = f.faceWith(db, char);
    var weight: u16 = 100;
    while (weight <= 900) : (weight += 100) db.found.put(db.gpa, .{ .cp = char, .weight = weight }, face) catch {};
    return true;
}

/// The number nanoui knows the best font with `char` by.
fn faceWith(f: *const ScriptFonts, db: anytype, char: u21) ?u32 {
    const catalog = f.installed.catalog orelse return null;
    var it = catalog.holding(char);
    while (it.next()) |font| {
        const face = faceOf(db, font) orelse continue;
        const loaded = db.load(face) orelse continue;
        if (loaded.glyphIndex(char) != 0) return face;
    }
    return null;
}

/// Null for a font nanoui can't read, such as a bitmap one.
fn faceOf(db: anytype, font: system.fonts.Font) ?u32 {
    for (db.faces.items, 0..) |face, i|
        if (face.index == font.index and face.memory == null and std.mem.eql(u8, face.path, font.path)) return @intCast(i);
    return null;
}

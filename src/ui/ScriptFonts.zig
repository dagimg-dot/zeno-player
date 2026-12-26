const std = @import("std");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const font_files = @import("font_files.zig");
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
    var own: Own = null;
    for (c.nodes.items) |*node| switch (node.content) {
        .text => |*text| if (!f.coversWith(c, text.str, &own)) {
            text.str = "";
        },
        else => {},
    };
}

/// Whether `text` can be drawn now. To be asked for text that is drawn after
/// the view, such as a tooltip's.
pub fn covers(f: *const ScriptFonts, c: *ui.Context, text: []const u8) bool {
    var own: Own = null;
    return f.coversWith(c, text, &own);
}

/// The number nanoui knows the window's own font by, null for none. Looked up
/// when a letter first needs it, which goes through every font by name, and
/// never kept for the next call: another window has other numbers, and another
/// font may have been chosen.
const Own = ??u32;

fn coversWith(f: *const ScriptFonts, c: *ui.Context, text: []const u8, own: *Own) bool {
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
        if (!f.coversChar(c, char, own)) all = false;
        i += n;
    }
    return all;
}

fn coversChar(f: *const ScriptFonts, c: *ui.Context, char: u21, own: *Own) bool {
    // Every window has its own.
    const db = &c.text.db;
    if (db.found.contains(.{ .cp = char, .weight = 400 })) return true;
    if (own.* == null) own.* = db.family(c.theme.font.?, 400, false);
    if (own.*.?) |number| if (db.load(number)) |font| if (font.glyphIndex(char) != 0) return true;
    if (!f.installed.known.load(.acquire)) {
        f.installed.start();
        return false;
    }
    // Null too: no font has it, and nanoui need not look for itself. Without
    // the memory to note it, it is looked up again.
    for (f.facesWith(db, char), 1..) |face, n| db.found.put(db.gpa, .{ .cp = char, .weight = @intCast(100 * n) }, face) catch {};
    return true;
}

/// The numbers nanoui knows the best font with `char` by, for the weights 100
/// to 900.
fn facesWith(f: *const ScriptFonts, db: anytype, char: u21) [9]?u32 {
    const catalog = f.installed.catalog orelse return @splat(null);
    var fonts = catalog.holding(char);
    while (fonts.next()) |font| {
        const face = faceOf(db, font) orelse continue;
        const loaded = db.load(face) orelse continue;
        if (loaded.glyphIndex(char) == 0) continue;

        var faces: [9]?u32 = @splat(face);
        var weights: [9]u16 = @splat(font.weight);
        var others = fonts.weights();
        // Their files are read once something is drawn in that weight.
        while (others.next()) |other| {
            const number = faceOf(db, other) orelse continue;
            for (&faces, &weights, 1..) |*best, *weight, n| if (isNearer(other.weight, weight.*, @intCast(100 * n))) {
                best.* = number;
                weight.* = other.weight;
            };
        }
        return faces;
    }
    return @splat(null);
}

/// Between two as near, bold text gets the heavier, and other text the lighter.
fn isNearer(weight: u16, than: u16, wanted: u16) bool {
    const far = @abs(@as(i32, weight) - wanted);
    const near = @abs(@as(i32, than) - wanted);
    return far < near or (far == near and (weight > than) == (wanted > 500));
}

/// Null without the memory to add it.
fn faceOf(db: anytype, font: system.fonts.Font) ?u32 {
    for (db.faces.items, 0..) |face, i|
        if (face.index == font.index and face.memory == null and std.mem.eql(u8, face.path, font.path)) return @intCast(i);
    // Under no name: it is only ever found by its number.
    return font_files.add(db, "", font) catch null;
}

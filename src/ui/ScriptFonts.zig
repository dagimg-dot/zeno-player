const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const fonts = @import("fonts.zig");

const ui = nanoui.ui;

/// Fonts for the scripts Lexend lacks, such as Ethiopic, Arabic or Chinese.
/// nanoui looks for one by reading font files until a character turns up,
/// while the window waits, and gives up after a few dozen. The system's
/// catalog knows what every font holds: a thread reads it once, and each
/// character's font is given to nanoui before it goes looking.
const ScriptFonts = @This();

gpa: std.mem.Allocator,
/// Called on the thread when the fonts are known.
ready: ?core.Callback = null,
thread: ?std.Thread = null,
/// Set by the thread, last: `catalog` is the main thread's after it.
known: std.atomic.Value(bool) = .init(false),
catalog: ?system.fonts.Catalog = null,

pub fn init(gpa: std.mem.Allocator) ScriptFonts {
    return .{ .gpa = gpa };
}

pub fn deinit(f: *ScriptFonts) void {
    if (f.thread) |thread| thread.join();
    if (f.catalog) |*catalog| catalog.deinit();
}

/// `f` must stay where it is from here on.
pub fn start(f: *ScriptFonts) void {
    if (!system.fonts.available or f.thread != null or f.known.load(.acquire)) return;
    f.thread = std.Thread.spawn(.{}, find, .{f}) catch |e| {
        std.log.warn("fonts for other scripts: {t}", .{e});
        f.known.store(true, .release);
        return;
    };
}

fn find(f: *ScriptFonts) void {
    f.catalog = .read();
    f.known.store(true, .release);
    if (f.ready) |ready| ready.run();
}

/// To be called before a view with fields. A field measures what is typed as it
/// takes it, and nanoui would then look for the letters itself, at length.
pub fn begin(f: *ScriptFonts, c: *ui.Context) void {
    f.start();
    _ = f.covers(c, c.input.chars);
    for (c.input.ops) |op| switch (op) {
        .insert => |text| _ = f.covers(c, text),
        .set_marked => |marked| _ = f.covers(c, marked.text),
        else => {},
    };
}

/// To be called once the view has made all its texts, before nanoui measures
/// them. A text whose font isn't known yet stays blank; `ready` says when to
/// draw again.
pub fn prepare(f: *ScriptFonts, c: *ui.Context) void {
    for (c.nodes.items) |*node| switch (node.content) {
        .text => |*text| if (!f.covers(c, text.str)) {
            text.str = "";
        },
        else => {},
    };
}

/// Whether `text` can be drawn now. To be asked for text that is drawn after
/// the view, such as a tooltip's.
pub fn covers(f: *ScriptFonts, c: *ui.Context, text: []const u8) bool {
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

fn coversChar(f: *ScriptFonts, c: *ui.Context, char: u21) bool {
    // Every window has its own.
    const db = &c.text.db;
    if (db.found.contains(char)) return true;
    if (db.family(fonts.family, 400, false)) |face| if (db.load(face)) |own| if (own.glyphIndex(char) != 0) return true;
    if (!f.known.load(.acquire)) {
        f.start();
        return false;
    }
    // Null too: no font has it, and nanoui need not look for itself. Without
    // the memory to note it, it is looked up again.
    db.found.put(db.gpa, char, f.faceWith(db, char)) catch {};
    return true;
}

/// The number nanoui knows the best font with `char` by.
fn faceWith(f: *const ScriptFonts, db: anytype, char: u21) ?u32 {
    const catalog = f.catalog orelse return null;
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

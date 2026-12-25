const std = @import("std");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const fonts = @import("fonts.zig");

const ui = nanoui.ui;

/// The fonts of this computer, as the system's catalog lists them. A thread
/// reads it once: it takes too long for a window to wait.
const InstalledFonts = @This();

/// Goes before a family's name where nanoui keeps it. nanoui has fonts by the
/// plain name too, but not all, and takes condensed ones for the rest.
const mark = "zeno:";
/// What nanoui has room for, mark and all.
const longest = 64;

const Family = struct {
    /// Its name, marked. Lives as long as the catalog.
    id: []const u8,
    refused: bool = false,

    fn name(family: Family) []const u8 {
        return family.id[mark.len..];
    }
};

gpa: std.mem.Allocator,
/// Called on the thread when the fonts are known.
ready: ?core.Callback = null,
thread: ?std.Thread = null,
/// Set by the thread, last: the rest is the main thread's after it.
known: std.atomic.Value(bool) = .init(false),
catalog: ?system.fonts.Catalog = null,
arena: std.heap.ArenaAllocator,
families: []Family = &.{},

pub fn init(gpa: std.mem.Allocator) InstalledFonts {
    return .{ .gpa = gpa, .arena = .init(gpa) };
}

pub fn deinit(f: *InstalledFonts) void {
    if (f.thread) |thread| thread.join();
    if (f.catalog) |*catalog| catalog.deinit();
    f.arena.deinit();
}

/// `f` must stay where it is from here on.
pub fn start(f: *InstalledFonts) void {
    if (!system.fonts.available or f.thread != null or f.known.load(.acquire)) return;
    f.thread = std.Thread.spawn(.{}, find, .{f}) catch |e| {
        std.log.warn("installed fonts: {t}", .{e});
        f.known.store(true, .release);
        return;
    };
}

fn find(f: *InstalledFonts) void {
    f.catalog = .read();
    f.list() catch |e| std.log.warn("installed fonts: {t}", .{e});
    f.known.store(true, .release);
    if (f.ready) |ready| ready.run();
}

fn list(f: *InstalledFonts) !void {
    const arena = f.arena.allocator();
    const all = try f.catalog.?.families(arena);
    var families: std.ArrayList(Family) = try .initCapacity(arena, all.len);
    for (all) |name| {
        if (mark.len + name.len > longest or fonts.own(name) != null) continue;
        families.appendAssumeCapacity(.{ .id = try std.mem.concat(arena, u8, &.{ mark, name }) });
    }
    f.families = families.items;
}

fn found(f: *const InstalledFonts) []Family {
    return if (f.known.load(.acquire)) f.families else &.{};
}

/// All that windows can be written in: Zeno's own first, then by name.
pub fn names(f: *const InstalledFonts, arena: std.mem.Allocator) error{OutOfMemory}![]const []const u8 {
    var all: std.ArrayList([]const u8) = try .initCapacity(arena, fonts.names.len + f.found().len);
    all.appendSliceAssumeCapacity(&fonts.names);
    for (f.found()) |family| if (!family.refused) all.appendAssumeCapacity(family.name());
    return all.items;
}

/// What stands for the font `name` in the theme of the window `c`, which can
/// be drawn with it from here on. Zeno's first font where there is no such
/// one, or none is known yet. To be called at the start of every frame.
pub fn use(f: *InstalledFonts, c: *ui.Context, name: []const u8) []const u8 {
    if (!system.fonts.available) return fonts.own(name) orelse fonts.names[0];
    letGo(c);
    if (fonts.own(name)) |own| return own;
    for (f.found()) |*family| if (std.ascii.eqlIgnoreCase(family.name(), name)) {
        if (!family.refused and f.give(c, family.*)) return family.id;
        family.refused = true;
        break;
    };
    return fonts.names[0];
}

/// Tells nanoui where the family's fonts are; every window has its own list.
fn give(f: *InstalledFonts, c: *ui.Context, family: Family) bool {
    const db = &c.text.db;
    if (db.family(family.id, 400, false) != null) return true;
    const before = db.faces.items.len;
    var faces = f.catalog.?.facesOf(family.name());
    while (faces.next()) |font| add(db, family.id, font) catch |e| {
        std.log.warn("the font {s}: {t}", .{ font.path, e });
    };
    const regular = db.family(family.id, 400, false) orelse return false;
    if (db.load(regular)) |font| if (font.glyphIndex('a') != 0) return true;
    std.log.warn("the font {s} can't be read", .{db.faces.items[regular].path});
    for (db.faces.items[before..]) |face| db.gpa.free(face.path);
    db.faces.shrinkRetainingCapacity(before);
    return false;
}

fn add(db: anytype, id: []const u8, font: system.fonts.Font) !void {
    const Face = std.meta.Elem(@TypeOf(db.faces.items));
    var style: @FieldType(Face, "style") = .{ .weight = font.weight };
    @memcpy(style.family[0..id.len], id);
    style.family_len = @intCast(id.len);
    const path = try db.gpa.dupe(u8, font.path);
    errdefer db.gpa.free(path);
    try db.faces.append(db.gpa, .{ .path = path, .index = font.index, .style = style });
}

/// Frees the files of the fonts tried before, once no text is drawn with them.
fn letGo(c: *ui.Context) void {
    const db = &c.text.db;
    while (idle(c)) |face| {
        const loaded = db.loaded.fetchRemove(face).?.value;
        db.gpa.free(loaded.bytes.data);
        db.gpa.destroy(loaded);
    }
}

fn idle(c: *ui.Context) ?u32 {
    var it = c.text.db.loaded.keyIterator();
    while (it.next()) |face| {
        const id = c.text.db.faces.items[face.*].style.name();
        if (!std.mem.startsWith(u8, id, mark)) continue;
        // The theme's, until it is taken up in this very frame.
        if (std.mem.eql(u8, id, c.text.family orelse "") or std.mem.eql(u8, id, c.theme.font orelse "")) continue;
        if (std.mem.indexOfScalar(u32, c.text.run_faces.items, face.*) == null) return face.*;
    }
    return null;
}

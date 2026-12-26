const std = @import("std");
const system = @import("zeno-system");
const Folder = @import("Folder.zig");

const io = std.testing.io;

extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;
extern "c" fn unsetenv(name: [*:0]const u8) c_int;

/// While it is there, the fonts put in it are all that this computer has.
const FontFolder = @This();

/// Which characters a font says it has.
pub const Letters = enum {
    all,
    /// In the list the system goes by, the last. nanoui goes by the first,
    /// which has none of them.
    disputed,
    /// A keyboard's, and none beyond.
    keyboard,
    /// What a window needs to be written in, and none beyond.
    english,
    /// Amharic's, and none of a keyboard's.
    amharic,
    /// Chinese ones, by the thousand.
    chinese,
};

pub const Font = struct {
    name: []const u8,
    weight: u16 = 400,
    /// Whether other weights can be made of it, a regular one among them.
    varies: bool = true,
    letters: Letters = .all,
};

/// It varies from thin to black, and is regular where nothing is asked of it.
const model = "src/ui/assets/fonts/Lexend-latin.ttf";

folder: *Folder,

/// Before the app starts looking for fonts; gone with `deinit`.
pub fn init(folder: *Folder) !FontFolder {
    if (!system.fonts.available) return error.SkipZigTest;
    const a = folder.arena.allocator();
    const root = try std.fs.path.joinZ(a, &.{ try std.process.currentPathAlloc(io, a), try folder.path("") });
    try folder.tmp.dir.createDir(io, "fonts", .default_dir);
    try folder.tmp.dir.writeFile(io, .{ .sub_path = "fonts.conf", .data = try std.fmt.allocPrint(a, "<fontconfig><dir>{s}fonts</dir><cachedir>{s}cache</cachedir></fontconfig>", .{ root, root }) });
    _ = setenv("FONTCONFIG_FILE", try std.fmt.allocPrintSentinel(a, "{s}fonts.conf", .{root}, 0), 1);
    return .{ .folder = folder };
}

pub fn deinit(_: FontFolder) void {
    _ = unsetenv("FONTCONFIG_FILE");
}

pub fn add(f: FontFolder, font: Font) !void {
    const a = f.folder.arena.allocator();
    var file: std.ArrayList(u8) = .empty;
    try file.appendSlice(a, try std.Io.Dir.cwd().readFileAlloc(io, model, a, .limited(1 << 20)));
    try replace(a, &file, "name", try renamed(a, file.items, font.name));
    std.mem.writeInt(u16, file.items[table(file.items, "OS/2").?.start + 4 ..][0..2], font.weight, .big);
    if (!font.varies) @memcpy(file.items[table(file.items, "fvar").?.entry..][0..4], "none");
    switch (font.letters) {
        .all => {},
        .disputed => try replace(a, &file, "cmap", try characters(a, &.{ &.{.{ 0xf020, 0xf07e }}, &.{ .{ ' ', '~' }, .{ '…', '…' } } })),
        .keyboard => try replace(a, &file, "cmap", try characters(a, &.{&.{.{ ' ', '~' }}})),
        .english => try replace(a, &file, "cmap", try characters(a, &.{&.{ .{ ' ', '~' }, .{ '…', '…' } }})),
        .amharic => try replace(a, &file, "cmap", try characters(a, &.{&.{.{ 'ሀ', 'ፚ' }}})),
        .chinese => try replace(a, &file, "cmap", try characters(a, &.{&chinese})),
    }
    try f.folder.tmp.dir.writeFile(io, .{ .sub_path = try std.fmt.allocPrint(a, "fonts/{s} {d}.ttf", .{ font.name, font.weight }), .data = file.items });
}

/// In runs: a character without a glyph doesn't count, and there are only so many.
const chinese = runs: {
    var runs: [110][2]u16 = undefined;
    for (&runs, 0..) |*run, i| run.* = .{ '一' + 100 * i, '一' + 100 * i + 99 };
    break :runs runs;
};

const Table = struct { entry: usize, start: usize, len: usize };

fn table(file: []const u8, tag: *const [4]u8) ?Table {
    for (0..int(u16, file, 4)) |i| {
        const entry = 12 + 16 * i;
        if (std.mem.eql(u8, file[entry..][0..4], tag)) return .{ .entry = entry, .start = int(u32, file, entry + 8), .len = int(u32, file, entry + 12) };
    }
    return null;
}

/// The new one goes to the end; nothing points to the old one any more.
fn replace(a: std.mem.Allocator, file: *std.ArrayList(u8), tag: *const [4]u8, with: []const u8) !void {
    try file.appendNTimes(a, 0, std.mem.alignForward(usize, file.items.len, 4) - file.items.len);
    const entry = table(file.items, tag).?.entry;
    std.mem.writeInt(u32, file.items[entry + 8 ..][0..4], @intCast(file.items.len), .big);
    std.mem.writeInt(u32, file.items[entry + 12 ..][0..4], @intCast(with.len), .big);
    try file.appendSlice(a, with);
}

/// The `name` table of `file`, with its family called `name`.
fn renamed(a: std.mem.Allocator, file: []const u8, name: []const u8) ![]const u8 {
    const at = table(file, "name").?;
    const old = file[at.start..][0..at.len];
    const count = int(u16, old, 2);
    const strings = old[int(u16, old, 4)..];
    var records: std.ArrayList(u8) = .empty;
    var text: std.ArrayList(u8) = .empty;
    for (0..count) |i| {
        const record = old[6 + 12 * i ..][0..12];
        const from = text.items.len;
        switch (int(u16, record, 6)) {
            // The family, and the font's whole name.
            1, 4 => for (name) |char| try text.appendSlice(a, &.{ 0, char }),
            else => try text.appendSlice(a, strings[int(u16, record, 10)..][0..int(u16, record, 8)]),
        }
        try records.appendSlice(a, record[0..8]);
        try put(a, &records, &.{ text.items.len - from, from });
    }
    var out: std.ArrayList(u8) = .empty;
    try put(a, &out, &.{ 0, count, 6 + records.items.len });
    try out.appendSlice(a, records.items);
    try out.appendSlice(a, text.items);
    return out.items;
}

/// A `cmap` table of these lists, each of runs of characters from the first to
/// the last. Any glyphs will do for them.
fn characters(a: std.mem.Allocator, lists: []const []const [2]u16) ![]const u8 {
    var head: std.ArrayList(u8) = .empty;
    var body: std.ArrayList(u8) = .empty;
    try put(a, &head, &.{ 0, lists.len });
    for (lists, 0..) |runs, i| {
        // For Unicode as such, then for Windows.
        try put(a, &head, &.{ 3 * i, 3 - 2 * i, 0, 4 + 8 * lists.len + body.items.len });
        // The one more ends the list.
        const n = runs.len + 1;
        try put(a, &body, &.{ 4, 16 + 8 * n, 0, 2 * n, 0, 0, 0 });
        for (runs) |run| try put(a, &body, &.{run[1]});
        try put(a, &body, &.{ 0xffff, 0 });
        for (runs) |run| try put(a, &body, &.{run[0]});
        try put(a, &body, &.{0xffff});
        for (runs) |run| try put(a, &body, &.{1 -% run[0]});
        try put(a, &body, &.{1});
        try body.appendNTimes(a, 0, 2 * n);
    }
    try head.appendSlice(a, body.items);
    return head.items;
}

fn put(a: std.mem.Allocator, out: *std.ArrayList(u8), numbers: []const usize) !void {
    for (numbers) |n| try out.appendSlice(a, &std.mem.toBytes(std.mem.nativeToBig(u16, @truncate(n))));
}

fn int(comptime T: type, bytes: []const u8, at: usize) T {
    return std.mem.readInt(T, bytes[at..][0..@sizeOf(T)], .big);
}

const std = @import("std");
const core = @import("zeno-core");
const Folders = @import("folders/root.zig").Folders;
const replace = @import("replace.zig");

const Settings = core.settings.Settings;
const settings_file = "settings.toml";
pub const old_file = "settings.toml.old";

pub const Loaded = union(enum) {
    settings: Settings,
    missing,
    /// There, but not understood. Without a line it couldn't be read at all.
    broken: core.settings.Problem,
};

pub fn load(io: std.Io, scratch: std.mem.Allocator, at: Folders) Loaded {
    var problem: core.settings.Problem = .{};
    return .{ .settings = read(io, scratch, at, &problem) catch |e| return switch (e) {
        error.FileNotFound => .missing,
        else => .{ .broken = problem },
    } };
}

fn read(io: std.Io, scratch: std.mem.Allocator, at: Folders, problem: *core.settings.Problem) !Settings {
    const path = try std.fs.path.join(scratch, &.{ at.settings, settings_file });
    const text = try std.Io.Dir.cwd().readFileAlloc(io, path, scratch, .limited(64 << 10));
    return .parse(scratch, text, problem);
}

/// Keeps what is in the file beside it, for when it is about to be replaced
/// without having been understood.
pub fn keepOld(io: std.Io, at: Folders) !void {
    var dir = try std.Io.Dir.cwd().openDir(io, at.settings, .{});
    defer dir.close(io);
    try dir.copyFile(settings_file, dir, old_file, io, .{});
}

pub fn save(io: std.Io, at: Folders, s: *const Settings) !void {
    var text: [4096]u8 = undefined;
    var w: std.Io.Writer = .fixed(&text);
    try s.write(&w);

    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, at.settings);
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buf, "{s}/{s}", .{ at.settings, settings_file });
    // A settings file linked from elsewhere (a dotfiles folder) is written
    // where it lives, so the link stays a link.
    var link_buf: [std.fs.max_path_bytes]u8 = undefined;
    var target_buf: [std.fs.max_path_bytes]u8 = undefined;
    const final = if (cwd.readLink(io, path, &link_buf)) |n| blk: {
        const link = link_buf[0..n];
        break :blk if (std.fs.path.isAbsolute(link)) link else try std.fmt.bufPrint(&target_buf, "{s}/{s}", .{ at.settings, link });
    } else |_| path;
    try replace.file(io, final, w.buffered());
}

pub fn addUserThemes(io: std.Io, at: Folders, lib: *core.themes.Library) void {
    var dir = std.Io.Dir.cwd().openDir(io, at.themes, .{ .iterate = true }) catch return;
    defer dir.close(io);
    const a = lib.arena.allocator();
    var it = dir.iterate();
    while (it.next(io) catch null) |entry| {
        const id = std.mem.cutSuffix(u8, entry.name, ".toml") orelse continue;
        if (!core.settings.validId(id)) continue;
        const text = dir.readFileAlloc(io, entry.name, a, .limited(64 << 10)) catch continue;
        lib.add(a.dupe(u8, id) catch return, text);
    }
}

const testing = std.testing;

fn testFolders(a: std.mem.Allocator, tmp: *const testing.TmpDir) !Folders {
    const root = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    return .{
        .settings = try std.fs.path.join(a, &.{ root, "config" }),
        .themes = try std.fs.path.join(a, &.{ root, "themes" }),
        .state = try std.fs.path.join(a, &.{ root, "state" }),
        .pictures = try std.fs.path.join(a, &.{ root, "pictures" }),
    };
}

test "settings saved are the settings loaded, and nothing saved means the defaults" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const at = try testFolders(arena.allocator(), &tmp);
    try testing.expectEqual(.missing, load(testing.io, arena.allocator(), at));
    try save(testing.io, at, &.{ .volume = 20 });
    try save(testing.io, at, &.{ .volume = 40 }); // a second save replaces the first
    try testing.expectEqual(40, load(testing.io, arena.allocator(), at).settings.volume);
}

test "a linked settings file is saved through the link, which stays a link" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const at = try testFolders(arena.allocator(), &tmp);
    try tmp.dir.createDirPath(io, "dotfiles");
    try tmp.dir.createDirPath(io, "config");
    try tmp.dir.writeFile(io, .{ .sub_path = "dotfiles/zeno.toml", .data = "" });
    try tmp.dir.symLink(io, "../dotfiles/zeno.toml", "config/" ++ settings_file, .{});
    try save(io, at, &.{ .volume = 15 });
    var buf: [256]u8 = undefined;
    _ = try tmp.dir.readLink(io, "config/" ++ settings_file, &buf);
    try testing.expectEqual(15, load(io, arena.allocator(), at).settings.volume);
}

test "a person's themes are the folder's .toml files with sound names" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const at = try testFolders(arena.allocator(), &tmp);
    var lib: core.themes.Library = .init(testing.allocator);
    defer lib.deinit();
    addUserThemes(io, at, &lib); // no folder yet
    try tmp.dir.createDirPath(io, "themes");
    try tmp.dir.writeFile(io, .{ .sub_path = "themes/mine.toml", .data = "[meta]\nname = \"Mine\"\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "themes/bad name!.toml", .data = "[meta]\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "themes/notes.txt", .data = "not a theme" });
    addUserThemes(io, at, &lib);
    try testing.expectEqual(1, lib.themes.items.len);
    try testing.expect(lib.find("mine") != null);
}

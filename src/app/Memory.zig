const std = @import("std");
const core = @import("zeno-core");
const system = @import("zeno-system");
const Notices = @import("Notices.zig");
const Saver = @import("Saver.zig");

/// What lasts from one run to the next: the settings, where each file was
/// left, and the last playlist with the names of its links. Without folders to keep them in, as in most
/// tests, nothing is saved.
const Memory = @This();

gpa: std.mem.Allocator,
io: std.Io,
notices: *Notices,
folders: ?system.Folders,
settings: core.Settings,
/// As last read or saved here: what differs from it was changed in this window.
saved: core.Settings = .{},
names: core.LinkNames,
/// Saves the rest. Null without `folders`.
saver: ?Saver = null,

pub fn init(gpa: std.mem.Allocator, io: std.Io, notices: *Notices, folders: ?system.Folders) Memory {
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    var m: Memory = .{ .gpa = gpa, .io = io, .notices = notices, .folders = folders, .settings = .{}, .names = .init(gpa) };
    if (folders) |at| switch (system.settings.load(io, scratch.allocator(), at)) {
        .settings => |s| m.settings = s,
        .missing => {},
        .broken => |problem| m.tellBroken(problem),
    };
    m.saved = m.settings;
    if (folders) |at| m.saver = .init(gpa, io, at.state);
    return m;
}

pub fn deinit(m: *Memory) void {
    if (m.saver) |*saver| saver.deinit();
    m.names.deinit();
}

/// Waits until places and the playlist are saved. False when the disk takes
/// too long.
pub fn finish(m: *Memory) bool {
    const saver = if (m.saver) |*saver| saver else return true;
    if (saver.finish()) return true;
    std.log.warn("the disk doesn't answer: where the last file was left isn't saved", .{});
    return false;
}

/// Its thread is still waiting for the disk.
pub fn isSaving(m: *Memory) bool {
    return if (m.saver) |*saver| saver.isSaving() else false;
}

fn tellBroken(m: *const Memory, problem: core.settings.Problem) void {
    var buf: [256]u8 = undefined;
    const what = if (problem.line == 0)
        std.fmt.bufPrint(&buf, "Zeno starts with its own. If you change one, your file is kept as {s}.", .{system.settings.old_file})
    else
        std.fmt.bufPrint(&buf, "Line {d} of settings.toml should be {s}. Zeno starts with its own settings. If you change one, your file is kept as {s}.", .{ problem.line, problem.message, system.settings.old_file });
    m.notices.warnUntilSeen("Your settings couldn't be read", what catch "");
}

/// Saves what was changed in this window. Another may have saved since, so
/// the rest stays as the file has it.
pub fn saveSettings(m: *Memory) void {
    const at = m.folders orelse return;
    m.saveChanges(at) catch |e| {
        m.notices.warn("Couldn't save your settings", @errorName(e));
        // On the way out nobody sees that.
        std.log.warn("the settings couldn't be saved: {t}", .{e});
    };
}

fn saveChanges(m: *Memory, at: system.Folders) !void {
    var scratch: std.heap.ArenaAllocator = .init(m.gpa);
    defer scratch.deinit();
    var whole = m.settings;
    if (!whole.takeChanges(&m.saved, &m.settings)) return;

    switch (system.settings.load(m.io, scratch.allocator(), at)) {
        .settings => |s| {
            whole = s;
            _ = whole.takeChanges(&m.saved, &m.settings);
        },
        .missing => {},
        // Without the copy the only one would be lost, so then nothing is saved.
        .broken => try system.settings.keepOld(m.io, at),
    }
    try system.settings.save(m.io, at, &whole);
    m.saved = m.settings;
}

pub fn position(m: *Memory, path: []const u8) f64 {
    const saver = if (m.saver) |*saver| saver else return 0;
    return saver.position(path) orelse 0;
}

/// Null forgets it.
pub fn setPosition(m: *Memory, path: []const u8, seconds: ?f64) void {
    const saver = if (m.saver) |*saver| saver else return;
    saver.setPosition(path, seconds) catch |e|
        std.log.warn("the position couldn't be saved: {t}", .{e});
}

pub fn session(m: *Memory, a: std.mem.Allocator) core.session.Session {
    const at = m.folders orelse return .{};
    return system.history.session(m.io, a, at.state);
}

pub fn saveSession(m: *Memory, playlist: *const core.Playlist) void {
    const saver = if (m.saver) |*saver| saver else return;
    // Without the file that was playing, the one after it goes on.
    const current = playlist.current orelse playlist.next();
    saver.saveSession(playlist.paths.items, &m.names, current) catch |e|
        std.log.warn("the playlist couldn't be saved: {t}", .{e});
}

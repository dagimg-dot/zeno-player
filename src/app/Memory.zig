const std = @import("std");
const core = @import("zeno-core");
const system = @import("zeno-system");
const Notices = @import("Notices.zig");

/// What lasts from one run to the next: the settings, where each file was
/// left, and the last playlist. Without folders to keep them in, as in most
/// tests, nothing is saved.
const Memory = @This();

gpa: std.mem.Allocator,
io: std.Io,
notices: *Notices,
folders: ?system.Folders,
settings: core.Settings,

pub fn init(gpa: std.mem.Allocator, io: std.Io, notices: *Notices, folders: ?system.Folders) Memory {
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    return .{
        .gpa = gpa,
        .io = io,
        .notices = notices,
        .folders = folders,
        .settings = if (folders) |at| system.settings.load(io, scratch.allocator(), at) else .{},
    };
}

pub fn saveSettings(m: *Memory) void {
    const at = m.folders orelse return;
    system.settings.save(m.io, at, &m.settings) catch |e| m.notices.warn("Couldn't save your settings", @errorName(e));
}

pub fn position(m: *Memory, path: []const u8) f64 {
    const at = m.folders orelse return 0;
    return system.history.position(m.io, m.gpa, at.state, path) orelse 0;
}

/// Null forgets it.
pub fn setPosition(m: *Memory, path: []const u8, seconds: ?f64) void {
    const at = m.folders orelse return;
    system.history.setPosition(m.io, m.gpa, at.state, path, seconds) catch |e|
        std.log.warn("the position couldn't be saved: {t}", .{e});
}

pub fn session(m: *Memory, a: std.mem.Allocator) core.session.Session {
    const at = m.folders orelse return .{};
    return system.history.session(m.io, a, at.state);
}

pub fn saveSession(m: *Memory, playlist: *const core.Playlist) void {
    const at = m.folders orelse return;
    system.history.saveSession(m.io, m.gpa, at.state, playlist.paths.items, playlist.current) catch |e|
        std.log.warn("the playlist couldn't be saved: {t}", .{e});
}

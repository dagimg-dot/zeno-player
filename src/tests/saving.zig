const builtin = @import("builtin");
const std = @import("std");
const system = @import("zeno-system");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const io = std.testing.io;

/// The file of places as a pipe: who reads it waits, as for a disk that is
/// busy, until `answer`. Then it is as if there had been no such file yet.
const Disk = struct {
    path: [:0]const u8,
    thread: std.Thread,
    /// Someone waits for it.
    reached: std.Io.Event = .unset,
    told: std.Io.Event = .unset,
    in_time: bool = true,

    /// Seconds until it answers by itself, so that a test fails and doesn't
    /// hang when it is the main thread that waits.
    const longest = 15;

    fn stick(d: *Disk, folder: *Folder) !void {
        const linux = std.os.linux;
        const home = try folder.home();
        d.* = .{ .path = try std.fs.path.joinZ(folder.arena.allocator(), &.{ home.state, "positions" }), .thread = undefined };
        try std.Io.Dir.cwd().createDirPath(io, home.state);
        std.Io.Dir.cwd().deleteFile(io, d.path) catch |e| if (e != error.FileNotFound) return e;
        try expectEqual(.SUCCESS, linux.errno(linux.mknodat(linux.AT.FDCWD, d.path, linux.S.IFIFO | 0o600, 0)));
        d.thread = try .spawn(.{}, hold, .{d});
    }

    fn hold(d: *Disk) void {
        // Opening it waits for the one who reads.
        const file = std.Io.Dir.cwd().openFile(io, d.path, .{ .mode = .write_only }) catch return;
        defer file.close(io);
        d.reached.set(io);
        d.told.waitTimeout(io, seconds(longest)) catch {
            d.in_time = false;
        };
        // Whoever came to read it now would wait for good.
        std.Io.Dir.cwd().deleteFile(io, d.path) catch {};
    }

    /// Until someone waits for it.
    fn reach(d: *Disk) !void {
        try d.reached.waitTimeout(io, seconds(longest));
    }

    fn answer(d: *Disk) !void {
        try d.reach();
        d.told.set(io);
        d.thread.join();
        try expect(d.in_time);
    }

    fn seconds(n: i64) std.Io.Timeout {
        return .{ .duration = .{ .raw = .fromSeconds(n), .clock = .awake } };
    }
};

fn at70(f: *Fixture) bool {
    return f.player.duration > 0 and @abs(f.player.time - 70) < 3;
}

fn saved(folder: *Folder, path: []const u8) !?f64 {
    return system.history.position(io, std.testing.allocator, (try folder.home()).state, path);
}

test "while the disk doesn't answer the next video opens, and each goes on from where it was left" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    const queue = &f.state.queue;
    queue.open(&.{ Fixture.long, Fixture.clip }, .replace);
    const long = queue.playlist.paths.items.len - 1;
    queue.play(long);
    try f.wait(Fixture.playing);
    f.player.seekTo(70, .frame);
    try f.wait(at70);
    try expect(f.state.memory.finish());

    var disk: Disk = undefined;
    try disk.stick(&folder);
    f.state.memory.setPosition(Fixture.clip, null);
    try disk.reach();
    queue.play(0);
    try f.wait(Fixture.opened);
    try expect(f.player.time < 5);
    queue.play(long);
    try f.wait(at70);
    try expect(f.state.memory.isSaving());

    try disk.answer();
    try expect(f.state.memory.finish());
    try expect(@abs((try saved(&folder, Fixture.long)).? - 70) < 3);
}

test "a file left somewhere else while its place is being saved has the later place" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    const memory = &f.state.memory;
    var disk: Disk = undefined;
    try disk.stick(&folder);
    memory.setPosition("/a.mkv", 100);
    try disk.reach();
    memory.setPosition("/b.mkv", 300);
    memory.setPosition("/a.mkv", 200);
    try expectEqual(200, memory.position("/a.mkv"));
    try expectEqual(300, memory.position("/b.mkv"));

    try disk.answer();
    try expect(memory.finish());
    try expectEqual(200, try saved(&folder, "/a.mkv"));
    try expectEqual(300, try saved(&folder, "/b.mkv"));
}

test "Zeno quits without a disk that doesn't answer, and with one that does saves everything" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    var folder: Folder = .init();
    defer folder.deinit();
    const home = try folder.home();
    var f: Fixture = undefined;
    try f.initAt(1180, 700, home);
    defer f.deinit();
    const memory = &f.state.memory;
    f.state.queue.open(&.{Fixture.long}, .replace);
    try f.wait(Fixture.playing);
    f.player.seekTo(70, .frame);
    try f.wait(at70);
    try expect(memory.finish());

    var disk: Disk = undefined;
    try disk.stick(&folder);
    f.state.playback.setVolume(40);
    memory.saver.?.patience = 0.05;
    f.state.close();
    try expect(memory.isSaving());

    try disk.answer();
    memory.saver.?.patience = 15;
    f.state.close();
    try expect(!memory.isSaving());
    try expect(@abs((try saved(&folder, Fixture.long)).? - 70) < 3);
    const a = folder.arena.allocator();
    try expectEqual(f.state.queue.playlist.current, system.history.session(io, a, home.state).current);
    try expectEqual(40, system.settings.load(io, a, home).settings.volume);
}

test "a folder that can't be written holds up nothing" {
    if (!std.Io.File.Permissions.has_executable_bit) return error.SkipZigTest;
    var folder: Folder = .init();
    defer folder.deinit();
    var f: Fixture = undefined;
    try f.initAt(1180, 700, try folder.home());
    defer f.deinit();
    const memory = &f.state.memory;
    memory.setPosition("/a.mkv", 100);
    try expect(memory.finish());
    try folder.tmp.dir.setFilePermissions(io, "state", .fromMode(0o500), .{});
    defer folder.tmp.dir.setFilePermissions(io, "state", .fromMode(0o700), .{}) catch {};
    memory.setPosition("/a.mkv", 200);
    try expect(memory.finish());
    // As it was when that was still possible.
    try expectEqual(100, memory.position("/a.mkv"));
}

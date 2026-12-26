const std = @import("std");
const Monitor = @import("Monitor.zig");

/// For tests: an Io on which the folders and files whose path has `mark` in
/// it are on a drive that answers one question at a time, as it is told to,
/// or never. All others are as quick as ever.
const TestDrive = @This();

const testing = std.testing;

/// Seconds. A busy machine is slow, not wrong.
pub const patience = 15;

/// The Io's functions are given nothing of ours, so there is one at a time.
var current: *TestDrive = undefined;

mark: []const u8,
main_thread: std.Thread.Id,
vtable: std.Io.VTable,
monitor: Monitor,
/// Guarded by the monitor, as all below.
answers: usize = 0,
/// Those asked so far, answered or not.
questions: usize = 0,
/// Of those, by the thread that made this: a window's would have been frozen.
frozen: usize = 0,
open_for_good: bool = false,
in_use: usize = 0,

/// `drive` must stay where it is until `deinit`.
pub fn init(drive: *TestDrive, mark: []const u8) void {
    const under = testing.io;
    drive.* = .{ .mark = mark, .main_thread = std.Thread.getCurrentId(), .vtable = under.vtable.*, .monitor = .{ .io = under } };
    drive.vtable.dirOpenDir = openDir;
    drive.vtable.dirOpenFile = openFile;
    current = drive;
}

/// Every thread that still asks is let go, and all its memory has to come back.
pub fn deinit(drive: *TestDrive) void {
    drive.waitUntilIdle() catch @panic("something was left behind");
}

pub fn io(drive: *TestDrive) std.Io {
    return .{ .userdata = testing.io.userdata, .vtable = &drive.vtable };
}

/// Lets it answer `n` more questions.
pub fn answer(drive: *TestDrive, n: usize) void {
    drive.monitor.lock();
    defer drive.monitor.unlock();
    drive.answers += n;
    drive.monitor.condition.broadcast(drive.monitor.io);
}

pub fn answerAll(drive: *TestDrive) void {
    drive.monitor.lock();
    defer drive.monitor.unlock();
    drive.open_for_good = true;
    drive.monitor.condition.broadcast(drive.monitor.io);
}

/// Only so many as it is told to from here on.
pub fn askAgain(drive: *TestDrive) void {
    drive.monitor.lock();
    defer drive.monitor.unlock();
    drive.open_for_good = false;
    drive.answers = 0;
}

/// Questions so far, answered or not.
pub fn asked(drive: *TestDrive) usize {
    drive.monitor.lock();
    defer drive.monitor.unlock();
    return drive.questions;
}

pub fn wasFrozen(drive: *TestDrive) bool {
    drive.monitor.lock();
    defer drive.monitor.unlock();
    return drive.frozen > 0;
}

/// Whether a thread is still busy with what it was asked for.
pub fn isInUse(drive: *TestDrive) bool {
    drive.monitor.lock();
    defer drive.monitor.unlock();
    return drive.in_use > 0;
}

pub fn waitForQuestions(drive: *TestDrive, n: usize) !void {
    for (0..patience * 1000) |_| {
        {
            drive.monitor.lock();
            defer drive.monitor.unlock();
            if (drive.questions >= n) return;
        }
        try testing.io.sleep(.fromMilliseconds(1), .awake);
    }
    return error.NeverAsked;
}

pub fn waitUntilIdle(drive: *TestDrive) !void {
    drive.answerAll();
    for (0..patience * 1000) |_| {
        {
            drive.monitor.lock();
            defer drive.monitor.unlock();
            if (drive.in_use == 0) return;
        }
        try testing.io.sleep(.fromMilliseconds(1), .awake);
    }
    return error.LeftBehind;
}

pub fn waitFor(count: *std.atomic.Value(u32), n: u32) !void {
    for (0..patience * 1000) |_| {
        if (count.load(.acquire) >= n) return;
        try testing.io.sleep(.fromMilliseconds(1), .awake);
    }
    return error.NeverHappened;
}

fn ask(drive: *TestDrive, path: []const u8) void {
    if (std.mem.indexOf(u8, path, drive.mark) == null) return;
    drive.monitor.lock();
    defer drive.monitor.unlock();
    drive.questions += 1;
    if (std.Thread.getCurrentId() == drive.main_thread) {
        drive.frozen += 1;
        return; // Or the test would never end.
    }
    while (drive.answers == 0 and !drive.open_for_good) if (!drive.monitor.waitFor(patience)) return;
    drive.answers -|= 1;
}

fn openDir(userdata: ?*anyopaque, dir: std.Io.Dir, path: []const u8, options: std.Io.Dir.OpenOptions) std.Io.Dir.OpenError!std.Io.Dir {
    current.ask(path);
    return testing.io.vtable.dirOpenDir(userdata, dir, path, options);
}

fn openFile(userdata: ?*anyopaque, dir: std.Io.Dir, path: []const u8, options: std.Io.Dir.OpenFileOptions) std.Io.File.OpenError!std.Io.File {
    current.ask(path);
    return testing.io.vtable.dirOpenFile(userdata, dir, path, options);
}

/// Counts what is in use, and tells of leaks as the usual one does.
pub fn allocator(drive: *TestDrive) std.mem.Allocator {
    return .{ .ptr = drive, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
}

fn alloc(ctx: *anyopaque, len: usize, alignment: std.mem.Alignment, ret: usize) ?[*]u8 {
    const drive: *TestDrive = @ptrCast(@alignCast(ctx));
    const got = testing.allocator.rawAlloc(len, alignment, ret) orelse return null;
    drive.monitor.lock();
    defer drive.monitor.unlock();
    drive.in_use += 1;
    return got;
}

fn resize(_: *anyopaque, memory: []u8, alignment: std.mem.Alignment, len: usize, ret: usize) bool {
    return testing.allocator.rawResize(memory, alignment, len, ret);
}

fn remap(_: *anyopaque, memory: []u8, alignment: std.mem.Alignment, len: usize, ret: usize) ?[*]u8 {
    return testing.allocator.rawRemap(memory, alignment, len, ret);
}

fn free(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, ret: usize) void {
    const drive: *TestDrive = @ptrCast(@alignCast(ctx));
    testing.allocator.rawFree(memory, alignment, ret);
    drive.monitor.lock();
    defer drive.monitor.unlock();
    drive.in_use -= 1;
}

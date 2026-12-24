const std = @import("std");
const windows = std.os.windows;
const power = @import("../root.zig");

pub fn obey(_: std.Io, order: power.Order) power.Answer {
    return if (switch (order) {
        .ask => |move| move == .shut_down or IsPwrSuspendAllowed() != 0,
        .go => |move| allow() and go(move),
        .warn => true,
        .run => unreachable,
    }) .yes else .no;
}

fn go(move: power.Move) bool {
    return switch (move) {
        .sleep => SetSuspendState(0, 0, 0) != 0,
        // Without force: apps with unsaved work can still stop it.
        .shut_down => InitiateShutdownW(null, null, 0, power_off, planned) == 0,
    };
}

/// Turns on the right to do either, which programs have but must ask for.
fn allow() bool {
    var token: windows.HANDLE = undefined;
    if (OpenProcessToken(GetCurrentProcess(), adjust | query, &token) == 0) return false;
    defer _ = CloseHandle(token);
    var rights: Rights = .{};
    if (LookupPrivilegeValueW(null, std.unicode.utf8ToUtf16LeStringLiteral("SeShutdownPrivilege"), &rights.id) == 0) return false;
    // It succeeds even when it changed nothing; what comes next tells.
    return AdjustTokenPrivileges(token, 0, &rights, 0, null, null) != 0;
}

const adjust = 0x20;
const query = 0x8;
const power_off = 0x8;
/// SHTDN_REASON_FLAG_PLANNED | SHTDN_REASON_MAJOR_APPLICATION
const planned = 0x8004_0000;

/// TOKEN_PRIVILEGES with one of them.
const Rights = extern struct {
    count: u32 = 1,
    id: extern struct { low: u32, high: i32 } = .{ .low = 0, .high = 0 },
    enabled: u32 = 0x2,
};

extern "kernel32" fn GetCurrentProcess() callconv(.winapi) windows.HANDLE;
extern "kernel32" fn CloseHandle(windows.HANDLE) callconv(.winapi) c_int;
extern "advapi32" fn OpenProcessToken(windows.HANDLE, access: u32, *windows.HANDLE) callconv(.winapi) c_int;
extern "advapi32" fn LookupPrivilegeValueW(system: ?[*:0]const u16, name: [*:0]const u16, id: *align(4) anyopaque) callconv(.winapi) c_int;
extern "advapi32" fn AdjustTokenPrivileges(windows.HANDLE, disable_all: c_int, *const Rights, size: u32, ?*Rights, ?*u32) callconv(.winapi) c_int;
extern "advapi32" fn InitiateShutdownW(machine: ?[*:0]const u16, message: ?[*:0]const u16, seconds: u32, flags: u32, reason: u32) callconv(.winapi) u32;
extern "powrprof" fn IsPwrSuspendAllowed() callconv(.winapi) u8;
extern "powrprof" fn SetSuspendState(hibernate: u8, force: u8, no_wake: u8) callconv(.winapi) u8;

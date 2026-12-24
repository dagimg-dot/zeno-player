const std = @import("std");
const env = @import("../../env.zig");
const Folders = @import("../Folders.zig");
const pictures = @import("pictures.zig");

const app = "zeno-player";

pub fn standard(io: std.Io, a: std.mem.Allocator) error{OutOfMemory}!?Folders {
    const home = env.get("HOME") orelse return null;
    const config = try base(a, home, "XDG_CONFIG_HOME", ".config");
    const data = try base(a, home, "XDG_DATA_HOME", ".local/share");
    const state = try base(a, home, "XDG_STATE_HOME", ".local/state");

    return .{
        .settings = try std.fs.path.join(a, &.{ config, app }),
        .themes = try std.fs.path.join(a, &.{ data, app, "themes" }),
        .state = try std.fs.path.join(a, &.{ state, app }),
        .pictures = try std.fs.path.join(a, &.{ try pictures.folder(io, a, home, config), "Zeno" }),
    };
}

fn base(a: std.mem.Allocator, home: []const u8, variable: [:0]const u8, fallback: []const u8) error{OutOfMemory}![]const u8 {
    return env.get(variable) orelse std.fs.path.join(a, &.{ home, fallback });
}

test {
    _ = pictures;
}

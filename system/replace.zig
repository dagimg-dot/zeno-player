const std = @import("std");

/// Replaces the file in one step, so a crash never leaves half of it.
pub fn file(io: std.Io, path: []const u8, data: []const u8) !void {
    const cwd = std.Io.Dir.cwd();
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const tmp = try std.fmt.bufPrint(&buf, "{s}.new", .{path});
    try cwd.writeFile(io, .{ .sub_path = tmp, .data = data });
    try std.Io.Dir.rename(cwd, tmp, cwd, path, io);
}

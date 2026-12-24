const std = @import("std");

const Args = @This();

pub const usage =
    \\usage: zeno-player [options] [FILE or FOLDER...]
    \\  --fullscreen      open full screen
    \\  --hwdec MODE      how mpv decodes with the GPU (auto-safe)
    \\  --bench SECONDS   play this long, print what was shown, and quit
    \\  --bar             keep the controls up
    \\  --version         print which version this is, and quit
    \\
;

paths: []const []const u8 = &.{},
full_screen: bool = false,
hwdec: [:0]const u8 = "auto-safe",
bench: ?u32 = null,
pin_controls: bool = false,
version: bool = false,

/// `args` come after the program's name. What it returns lives in `a`.
pub fn parse(a: std.mem.Allocator, args: []const [:0]const u8) error{ OutOfMemory, Usage }!Args {
    var out: Args = .{};
    var paths: std.ArrayList([]const u8) = .empty;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--fullscreen")) {
            out.full_screen = true;
        } else if (std.mem.eql(u8, arg, "--bar")) {
            out.pin_controls = true;
        } else if (std.mem.eql(u8, arg, "--version")) {
            out.version = true;
        } else if (std.mem.eql(u8, arg, "--bench")) {
            i += 1;
            if (i == args.len) return error.Usage;
            out.bench = std.fmt.parseInt(u32, args[i], 10) catch return error.Usage;
        } else if (std.mem.eql(u8, arg, "--hwdec")) {
            i += 1;
            if (i == args.len) return error.Usage;
            out.hwdec = args[i];
        } else if (std.mem.eql(u8, arg, "--")) {
            for (args[i + 1 ..]) |path| try paths.append(a, path);
            break;
        } else if (std.mem.startsWith(u8, arg, "--")) {
            return error.Usage;
        } else try paths.append(a, arg);
    }
    out.paths = paths.items;
    return out;
}

test "options and files in any order; after -- everything is a file" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const got = try parse(arena.allocator(), &.{ "a.mkv", "--fullscreen", "--bench", "8", "b.mkv", "--", "--odd.mkv" });
    try std.testing.expect(got.full_screen);
    try std.testing.expectEqual(8, got.bench.?);
    try std.testing.expectEqualDeep(&[_][]const u8{ "a.mkv", "b.mkv", "--odd.mkv" }, got.paths);
}

test "the version can be asked for" {
    const got = try parse(std.testing.allocator, &.{"--version"});
    try std.testing.expect(got.version);
}

test "an unknown option or a missing value is refused" {
    try std.testing.expectError(error.Usage, parse(std.testing.allocator, &.{"--nope"}));
    try std.testing.expectError(error.Usage, parse(std.testing.allocator, &.{"--bench"}));
}

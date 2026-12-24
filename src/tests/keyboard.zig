const std = @import("std");
const Command = @import("zeno-app").Command;
const Fixture = @import("Fixture.zig");
const expectEqual = std.testing.expectEqual;

test "left and right seek, up and down change the volume" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    f.state.queue.open(&.{Fixture.clip}, .replace);
    try f.wait(Fixture.opened);
    f.state.queue.togglePause();

    f.t.key(.right);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time > 4;
        }
    }.done);
    f.t.key(.left);
    try f.wait(struct {
        fn done(x: *Fixture) bool {
            return x.player.time < 2;
        }
    }.done);

    f.t.key(.down);
    f.t.key(.down);
    try expectEqual(90, f.state.memory.settings.volume);
    f.t.key(.up);
    try expectEqual(95, f.state.memory.settings.volume);
    f.t.key(.up);
    f.t.key(.up);
    try expectEqual(100, f.state.memory.settings.volume);
}

test "the README names every key" {
    const a = std.testing.allocator;
    const readme = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, "README.md", a, .limited(1 << 20));
    defer a.free(readme);
    for (std.enums.values(Command)) |command| {
        if (command.key().len == 0) continue;
        var buf: [16]u8 = undefined;
        const named = try std.fmt.bufPrint(&buf, "`{s}`", .{command.key()});
        if (std.mem.find(u8, readme, named) == null) {
            std.debug.print("missing: {s}\n", .{named});
            return error.KeyNotInReadme;
        }
    }
}

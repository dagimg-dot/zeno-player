const std = @import("std");
const system = @import("zeno-system");
const Fixture = @import("Fixture.zig");
const Folder = @import("Folder.zig");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const io = std.testing.io;

fn write(folder: *Folder, text: []const u8) !void {
    try folder.tmp.dir.createDirPath(io, "settings");
    try folder.tmp.dir.writeFile(io, .{ .sub_path = "settings/settings.toml", .data = text });
}

fn read(folder: *Folder, name: []const u8) ![]const u8 {
    return folder.tmp.dir.readFileAlloc(io, name, folder.arena.allocator(), .limited(1 << 16));
}

fn onDisk(folder: *Folder) !system.settings.Loaded {
    return system.settings.load(io, folder.arena.allocator(), try folder.home());
}

test "a mistake in the settings file is told, and what was in it isn't lost" {
    var folder: Folder = .init();
    defer folder.deinit();
    const mine = "[sound]\nvolume = 35\n[timer]\nsleep_command = 'systemctl hibernate'\n";
    try write(&folder, mine);
    {
        var f: Fixture = undefined;
        try f.initAt(1180, 700, try folder.home());
        defer f.deinit();
        f.t.settle(0.5);
        try expect(f.t.containsText("Your settings couldn't be read"));
        try expect(f.t.containsText("Line 4 of settings.toml"));
        // Nothing was changed, so the file is left to be put right.
        f.state.close();
        try expectEqualStrings(mine, try read(&folder, "settings/settings.toml"));

        f.state.playback.setVolume(60);
        f.state.close();
    }
    try expectEqualStrings(mine, try read(&folder, "settings/settings.toml.old"));
    try expectEqual(60, (try onDisk(&folder)).settings.volume);
}

test "settings that can't even be read are not written over" {
    if (!std.Io.File.Permissions.has_executable_bit) return error.SkipZigTest;
    var folder: Folder = .init();
    defer folder.deinit();
    try write(&folder, "[sound]\nvolume = 35\n");
    {
        const file = try folder.tmp.dir.openFile(io, "settings/settings.toml", .{});
        defer file.close(io);
        try file.setPermissions(io, .fromMode(0));

        var f: Fixture = undefined;
        try f.initAt(1180, 700, try folder.home());
        defer f.deinit();
        f.state.playback.setVolume(60);
        f.state.close();
        f.t.settle(0.5);
        try expect(f.t.containsText("Couldn't save your settings"));
        try file.setPermissions(io, .fromMode(0o644));
    }
    try expectEqual(35, (try onDisk(&folder)).settings.volume);
}

test "two windows keep each other's settings, whichever closes last" {
    var folder: Folder = .init();
    defer folder.deinit();
    const home = try folder.home();
    var one: Fixture = undefined;
    try one.initAt(1180, 700, home);
    defer one.deinit();
    var other: Fixture = undefined;
    try other.initAt(1180, 700, home);
    defer other.deinit();

    one.state.playback.setVolume(40);
    other.state.look.setAppearance(.light);
    other.state.close();
    one.state.close();
    const both = (try onDisk(&folder)).settings;
    try expectEqual(40, both.volume);
    try expectEqual(.light, both.appearance);

    // What was saved once isn't a change any more.
    other.state.playback.setVolume(70);
    other.state.close();
    one.state.close();
    try expectEqual(70, (try onDisk(&folder)).settings.volume);
}

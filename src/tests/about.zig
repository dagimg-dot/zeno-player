const std = @import("std");
const app = @import("zeno-app");
const Fixture = @import("Fixture.zig");
const expect = std.testing.expect;
const expectEqualStrings = std.testing.expectEqualStrings;

/// Stands in for the browser: it writes down the last address it was given.
const Browser = struct {
    var buf: [1024]u8 = undefined;
    var given: []const u8 = "";
    var works = true;

    fn browse(address: []const u8) bool {
        given = buf[0..address.len];
        @memcpy(buf[0..address.len], address);
        return works;
    }

    fn plugIn(f: *Fixture) void {
        given = "";
        works = true;
        f.state.about.version = "1.2.3";
        f.state.about.commit = "abc1234";
        f.state.about.browse = browse;
    }
};

test "the About page tells the version, and its buttons open Zeno's pages" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    Browser.plugIn(&f);
    f.state.settings_window.show(.about);
    f.settings.settle(0.3);
    try expect(f.settings.hasText("Version 1.2.3 - Commit abc1234"));
    try expect(std.mem.startsWith(u8, f.state.about.mpv.slice(), "mpv "));
    try f.shootSettings("about");

    try f.settings.clickText("GitHub");
    try expectEqualStrings("https://github.com/dagimg-dot/zeno-player", Browser.given);
    try f.settings.clickText("Documentation");
    try expectEqualStrings("https://github.com/dagimg-dot/zeno-player#readme", Browser.given);
    // What is asked of everyone who reports one is there already.
    try f.settings.clickText("Report a bug");
    try expect(std.mem.startsWith(u8, Browser.given, "https://github.com/dagimg-dot/zeno-player/issues/new?body=%0A%0AZeno%201.2.3%20%28abc1234%29%2C%20Zig%20"));
    try expect(std.mem.indexOfScalar(u8, Browser.given, ' ') == null);
    try std.testing.expectEqual(0, f.state.notices.warnings.items.len);
}

test "without a browser the page's address is told, to open it elsewhere" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    Browser.plugIn(&f);
    Browser.works = false;
    f.state.settings_window.show(.about);
    f.settings.settle(0.3);
    try f.settings.clickText("GitHub");
    try expectEqualStrings("https://github.com/dagimg-dot/zeno-player", f.state.notices.warnings.items[0].detail);
}

test "built from an archive of the code, the About page leaves the commit out" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    Browser.plugIn(&f);
    f.state.about.commit = "";
    f.state.settings_window.show(.about);
    f.settings.settle(0.3);
    try expect(f.settings.hasText("Version 1.2.3"));
}

test "someone who looks for where to report a bug is led to the About page" {
    var f: Fixture = undefined;
    try f.init(1180, 700);
    defer f.deinit();
    const w = &f.state.settings_window;
    w.show(.subtitles);
    w.query.set("bug");
    f.settings.settle(0.3);
    try f.settings.clickText("About");
    try std.testing.expectEqual(app.Section.about, w.section());
}

const std = @import("std");
const core = @import("zeno-core");
const Options = @import("../Options.zig");
const SdBus = @import("../../linux/SdBus.zig");

const check = SdBus.check;
const more = SdBus.more;

const destination = "org.freedesktop.portal.Desktop";
const object = "/org/freedesktop/portal/desktop";
const forever = std.math.maxInt(u64);

/// The files picked, none when the picker was dismissed. Returns only then.
pub fn pick(a: std.mem.Allocator, options: Options) ![]const []const u8 {
    var answer: Answer = .{ .a = a, .bus = try .load() };
    try answer.wait(options);
    return answer.paths.items;
}

const Answer = struct {
    a: std.mem.Allocator,
    bus: SdBus,
    paths: std.ArrayList([]const u8) = .empty,
    answered: bool = false,
    /// The desktop's file chooser went away without an answer.
    gone: bool = false,

    fn wait(r: *Answer, options: Options) !void {
        var opened: ?*SdBus.Bus = null;
        try check(r.bus.sd_bus_open_user(&opened));
        const b = opened.?;
        defer _ = r.bus.sd_bus_flush_close_unref(b);

        // Listening before asking, on the path the portal will answer from,
        // so a quick answer isn't missed.
        var token_buf: [32]u8 = undefined;
        const token = try std.fmt.bufPrintSentinel(&token_buf, "zeno{d}", .{std.os.linux.gettid()}, 0);
        const path = try r.responsePath(b, token);
        try check(r.bus.sd_bus_match_signal(b, null, destination, path, "org.freedesktop.portal.Request", "Response", onResponse, r));
        try check(r.bus.sd_bus_match_signal(b, null, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameOwnerChanged", onOwnerChanged, r));
        try ask(&r.bus, b, options, token);

        while (!r.answered) {
            if (r.gone) return error.FileChooserGone;
            const did = r.bus.sd_bus_process(b, null);
            try check(did);
            if (did == 0) try check(r.bus.sd_bus_wait(b, forever));
        }
    }

    fn responsePath(r: *Answer, b: *SdBus.Bus, token: []const u8) ![:0]const u8 {
        var name: ?[*:0]const u8 = null;
        try check(r.bus.sd_bus_get_unique_name(b, &name));
        const sender = try r.a.dupe(u8, std.mem.trimStart(u8, std.mem.span(name.?), ":"));
        std.mem.replaceScalar(u8, sender, '.', '_');
        return std.fmt.allocPrintSentinel(r.a, object ++ "/request/{s}/{s}", .{ sender, token }, 0);
    }

    fn onResponse(m: *SdBus.Message, ctx: ?*anyopaque, _: *SdBus.Error) callconv(.c) c_int {
        const r: *Answer = @ptrCast(@alignCast(ctx));
        r.answered = true;
        r.read(m) catch |e| std.log.warn("file picker's answer: {t}", .{e});
        return 0;
    }

    /// Of any name on the bus. The one that comes to answer had no owner.
    fn onOwnerChanged(m: *SdBus.Message, ctx: ?*anyopaque, _: *SdBus.Error) callconv(.c) c_int {
        const r: *Answer = @ptrCast(@alignCast(ctx));
        var name: ?[*:0]const u8 = null;
        var old: ?[*:0]const u8 = null;
        var new: ?[*:0]const u8 = null;
        if (r.bus.sd_bus_message_read(m, "sss", &name, &old, &new) < 0) return 0;
        if (std.mem.eql(u8, std.mem.span(name.?), destination) and old.?[0] != 0) r.gone = true;
        return 0;
    }

    /// The answer: a code (0 when something was picked) and a table that
    /// holds the files as links under "uris".
    fn read(r: *Answer, m: *SdBus.Message) !void {
        var code: u32 = 0;
        try check(r.bus.sd_bus_message_read(m, "u", &code));
        if (code != 0) return;
        try check(r.bus.sd_bus_message_enter_container(m, 'a', "{sv}"));
        while (try more(r.bus.sd_bus_message_enter_container(m, 'e', "sv"))) {
            var key: ?[*:0]const u8 = null;
            try check(r.bus.sd_bus_message_read(m, "s", &key));
            if (std.mem.eql(u8, std.mem.span(key.?), "uris")) {
                try check(r.bus.sd_bus_message_enter_container(m, 'v', "as"));
                try check(r.bus.sd_bus_message_enter_container(m, 'a', "s"));
                var link: ?[*:0]const u8 = null;
                while (try more(r.bus.sd_bus_message_read(m, "s", &link)))
                    if (try core.uri.filePath(r.a, std.mem.span(link.?))) |p| try r.paths.append(r.a, p);
                try check(r.bus.sd_bus_message_exit_container(m));
                try check(r.bus.sd_bus_message_exit_container(m));
            } else try check(r.bus.sd_bus_message_skip(m, "v"));
            try check(r.bus.sd_bus_message_exit_container(m));
        }
    }
};

fn ask(bus: *const SdBus, b: *SdBus.Bus, options: Options, token: [:0]const u8) !void {
    var made: ?*SdBus.Message = null;
    const method = switch (options.mode) {
        .open => "OpenFile",
        .save => "SaveFile",
    };
    try check(bus.sd_bus_message_new_method_call(b, &made, destination, object, "org.freedesktop.portal.FileChooser", method));
    const m = made.?;
    defer _ = bus.sd_bus_message_unref(m);

    try check(bus.sd_bus_message_append(m, "ss", "", options.title.ptr));
    try check(bus.sd_bus_message_open_container(m, 'a', "{sv}"));
    try check(bus.sd_bus_message_append(m, "{sv}", "handle_token", "s", token.ptr));
    switch (options.mode) {
        .open => try check(bus.sd_bus_message_append(m, "{sv}", "multiple", "b", @as(c_int, 1))),
        .save => |name| try check(bus.sd_bus_message_append(m, "{sv}", "current_name", "s", name.ptr)),
    }
    if (options.filter) |f| try appendFilter(bus, m, f);
    try check(bus.sd_bus_message_close_container(m));

    var err: SdBus.Error = .{};
    defer bus.sd_bus_error_free(&err);
    try check(bus.sd_bus_call(b, m, 0, &err, null));
}

/// "filters", an a(sa(us)): one named group of patterns. Patterns heed case,
/// so each ending is given in small letters and in capitals.
fn appendFilter(bus: *const SdBus, m: *SdBus.Message, f: Options.Filter) !void {
    try check(bus.sd_bus_message_open_container(m, 'e', "sv"));
    try check(bus.sd_bus_message_append(m, "s", "filters"));
    try check(bus.sd_bus_message_open_container(m, 'v', "a(sa(us))"));
    try check(bus.sd_bus_message_open_container(m, 'a', "(sa(us))"));
    try check(bus.sd_bus_message_open_container(m, 'r', "sa(us)"));
    try check(bus.sd_bus_message_append(m, "s", f.name.ptr));
    try check(bus.sd_bus_message_open_container(m, 'a', "(us)"));
    for (f.extensions) |ext| {
        var small: [24]u8 = undefined;
        var capital: [24]u8 = undefined;
        const pattern = try std.fmt.bufPrintSentinel(&small, "*.{s}", .{ext}, 0);
        const glob: u32 = 0;
        try check(bus.sd_bus_message_append(m, "(us)", glob, pattern.ptr));
        capital[pattern.len] = 0;
        _ = std.ascii.upperString(&capital, pattern);
        try check(bus.sd_bus_message_append(m, "(us)", glob, @as([*:0]const u8, @ptrCast(&capital))));
    }
    for (0..5) |_| try check(bus.sd_bus_message_close_container(m)); // (us) list, group, list, variant, entry
}

test {
    _ = @import("tests.zig");
}

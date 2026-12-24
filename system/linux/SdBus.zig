const std = @import("std");

/// D-Bus through sd-bus. It is looked for while Zeno runs, not when it is
/// built: systems without systemd have the same library under another name,
/// or none, and then the file picker, the media keys and what the timer does
/// to the computer are missing.
const Library = @This();

const names = [_][:0]const u8{ "libsystemd.so.0", "libelogind.so.0", "libbasu.so.0" };

pub const Bus = opaque {};
pub const Message = opaque {};
pub const Slot = opaque {};

pub const Error = extern struct {
    name: ?[*:0]const u8 = null,
    message: ?[*:0]const u8 = null,
    need_free: c_int = 0,
};

pub const Handler = *const fn (m: *Message, ctx: ?*anyopaque, err: *Error) callconv(.c) c_int;
pub const Access = *const fn (bus: *Bus, path: [*:0]const u8, interface: [*:0]const u8, property: [*:0]const u8, value: *Message, ctx: ?*anyopaque, err: *Error) callconv(.c) c_int;

/// How others learn that a property has changed.
pub const News = enum { never, announced, asked_for };

/// A line of an interface offered to others: the library answers for it, and
/// describes it to who asks. In the library's first form, which all its
/// versions take.
pub const Entry = extern struct {
    head: packed struct(u64) { kind: u8, flags: u56 = 0 },
    of: extern union {
        start: extern struct { entry_size: usize },
        method: extern struct { name: [*:0]const u8, takes: [*:0]const u8, gives: [*:0]const u8, handler: Handler, offset: usize = 0 },
        signal: extern struct { name: [*:0]const u8, holds: [*:0]const u8 },
        property: extern struct { name: [*:0]const u8, holds: [*:0]const u8, get: Access, set: ?Access, offset: usize = 0 },
    },

    const constant = 1 << 4;
    const emits_change = 1 << 5;

    pub const start: Entry = .{ .head = .{ .kind = '<' }, .of = .{ .start = .{ .entry_size = @sizeOf(Entry) } } };
    pub const end: Entry = .{ .head = .{ .kind = '>' }, .of = .{ .start = .{ .entry_size = 0 } } };

    /// Its answer must be of the types it `gives`.
    pub fn method(name: [*:0]const u8, takes: [*:0]const u8, gives: [*:0]const u8, handler: Handler) Entry {
        return .{ .head = .{ .kind = 'M' }, .of = .{ .method = .{ .name = name, .takes = takes, .gives = gives, .handler = handler } } };
    }

    pub fn signal(name: [*:0]const u8, holds: [*:0]const u8) Entry {
        return .{ .head = .{ .kind = 'S' }, .of = .{ .signal = .{ .name = name, .holds = holds } } };
    }

    /// Without `set` it can only be read.
    pub fn property(name: [*:0]const u8, holds: [*:0]const u8, news: News, get: Access, set: ?Access) Entry {
        return .{
            .head = .{ .kind = if (set != null) 'W' else 'P', .flags = switch (news) {
                .never => constant,
                .announced => emits_change,
                .asked_for => 0,
            } },
            .of = .{ .property = .{ .name = name, .holds = holds, .get = get, .set = set } },
        };
    }
};

sd_bus_open_user: *const fn (bus: *?*Bus) callconv(.c) c_int,
sd_bus_open_system: *const fn (bus: *?*Bus) callconv(.c) c_int,
sd_bus_flush_close_unref: *const fn (bus: ?*Bus) callconv(.c) ?*Bus,
sd_bus_get_unique_name: *const fn (bus: *Bus, name: *?[*:0]const u8) callconv(.c) c_int,
sd_bus_match_signal: *const fn (bus: *Bus, slot: ?*?*Slot, sender: [*:0]const u8, path: [*:0]const u8, interface: [*:0]const u8, member: [*:0]const u8, handler: Handler, ctx: ?*anyopaque) callconv(.c) c_int,
sd_bus_request_name: *const fn (bus: *Bus, name: [*:0]const u8, flags: u64) callconv(.c) c_int,
sd_bus_add_object_vtable: *const fn (bus: *Bus, slot: ?*?*Slot, path: [*:0]const u8, interface: [*:0]const u8, entries: [*]const Entry, ctx: ?*anyopaque) callconv(.c) c_int,
sd_bus_emit_properties_changed_strv: *const fn (bus: *Bus, path: [*:0]const u8, interface: [*:0]const u8, names: [*:null]const ?[*:0]const u8) callconv(.c) c_int,
sd_bus_emit_signal: *const fn (bus: *Bus, path: [*:0]const u8, interface: [*:0]const u8, member: [*:0]const u8, types: [*:0]const u8, ...) callconv(.c) c_int,
sd_bus_reply_method_return: *const fn (call: *Message, types: [*:0]const u8, ...) callconv(.c) c_int,
sd_bus_get_fd: *const fn (bus: *Bus) callconv(.c) c_int,
sd_bus_get_events: *const fn (bus: *Bus) callconv(.c) c_int,
sd_bus_get_timeout: *const fn (bus: *Bus, until_usec: *u64) callconv(.c) c_int,
sd_bus_process: *const fn (bus: *Bus, m: ?*?*Message) callconv(.c) c_int,
sd_bus_wait: *const fn (bus: *Bus, timeout_usec: u64) callconv(.c) c_int,
sd_bus_call: *const fn (bus: *Bus, m: *Message, timeout_usec: u64, err: ?*Error, reply: ?*?*Message) callconv(.c) c_int,
sd_bus_error_free: *const fn (err: *Error) callconv(.c) void,
/// Answers what the handler is to return.
sd_bus_error_set: *const fn (err: *Error, name: [*:0]const u8, message: [*:0]const u8) callconv(.c) c_int,

sd_bus_message_new_method_call: *const fn (bus: *Bus, m: *?*Message, destination: [*:0]const u8, path: [*:0]const u8, interface: [*:0]const u8, member: [*:0]const u8) callconv(.c) c_int,
sd_bus_message_get_member: *const fn (m: *Message) callconv(.c) ?[*:0]const u8,
sd_bus_message_unref: *const fn (m: ?*Message) callconv(.c) ?*Message,
sd_bus_message_append: *const fn (m: *Message, types: [*:0]const u8, ...) callconv(.c) c_int,
sd_bus_message_open_container: *const fn (m: *Message, kind: u8, contents: [*:0]const u8) callconv(.c) c_int,
sd_bus_message_close_container: *const fn (m: *Message) callconv(.c) c_int,
sd_bus_message_read: *const fn (m: *Message, types: [*:0]const u8, ...) callconv(.c) c_int,
sd_bus_message_skip: *const fn (m: *Message, types: ?[*:0]const u8) callconv(.c) c_int,
sd_bus_message_enter_container: *const fn (m: *Message, kind: u8, contents: [*:0]const u8) callconv(.c) c_int,
sd_bus_message_exit_container: *const fn (m: *Message) callconv(.c) c_int,

pub fn check(result: c_int) error{Bus}!void {
    if (result < 0) return error.Bus;
}

/// For what answers 0 at the end of a list.
pub fn more(result: c_int) error{Bus}!bool {
    try check(result);
    return result > 0;
}

/// It stays loaded from then on.
pub fn load() error{NoDBusLibrary}!Library {
    return loadFirst(&names);
}

fn loadFirst(of: []const [:0]const u8) error{NoDBusLibrary}!Library {
    for (of) |name| {
        var file = std.DynLib.openZ(name) catch continue;
        return functions(&file) orelse {
            file.close();
            continue;
        };
    }
    return error.NoDBusLibrary;
}

fn functions(file: *std.DynLib) ?Library {
    var library: Library = undefined;
    inline for (@typeInfo(Library).@"struct".field_names) |name| {
        @field(library, name) = file.lookup(@FieldType(Library, name), name) orelse return null;
    }
    return library;
}

test "a system without the library, or with another under its name, is told apart" {
    try std.testing.expectError(error.NoDBusLibrary, loadFirst(&.{"libzeno-has-no-such.so.0"}));
    try std.testing.expectError(error.NoDBusLibrary, loadFirst(&.{"libc.so.6"}));
}

test "the library is found under any of its names" {
    _ = load() catch return error.SkipZigTest;
    _ = try loadFirst(&(.{"libzeno-has-no-such.so.0"} ++ names));
}

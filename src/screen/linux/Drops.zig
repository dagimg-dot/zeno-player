const std = @import("std");
const nanoui = @import("nanoui");
const core = @import("zeno-core");
const client = @import("client.zig");
const protocol = @import("protocol.zig");

const linux = std.os.linux;
const device_event = protocol.wl_data_device.event;
const offer_request = protocol.wl_data_offer;

/// Files dragged onto the window from other apps. nanoui's views know of
/// drops, but its Wayland backend doesn't hear them; this listens on a data
/// device of its own and hands the window the drag and what was dropped.
const Drops = @This();

const file_list = "text/uri-list";
/// More than any drag of files, and an end to one that never stops.
const max_bytes = 16 << 20;

gpa: std.mem.Allocator,
display: *client.Display,
window: *nanoui.Window,
device: u32 = 0,
/// Announced, but not yet said to be a drag or the clipboard.
announced: Offer = .{},
over: Offer = .{},
at: nanoui.ui.Point = .{},
reading: ?*Reading = null,

const Offer = struct {
    id: u32 = 0,
    files: bool = false,
};

/// Dropped files on their way through a pipe: the other app writes in its own time.
const Reading = struct {
    drops: *Drops,
    offer: u32,
    at: nanoui.ui.Point,
    fd: linux.fd_t,
    watch: nanoui.fdwatch.Watch = undefined,
    text: std.ArrayList(u8) = .empty,
};

/// `drops` must stay where it is from here on.
pub fn init(drops: *Drops, gpa: std.mem.Allocator, window: *nanoui.Window) !void {
    const d = window.app.display_conn orelse return error.NoWayland;
    drops.* = .{ .gpa = gpa, .display = d, .window = window };
    // Drags are answered with requests that version 3 brought.
    if (d.data_devices == 0 or d.data_devices_version < 3 or d.seat == 0) return;
    drops.device = try d.make(client.handler(Drops, drops, onDevice));
    d.request(d.data_devices, protocol.wl_data_device_manager.get_data_device, &.{ .{ .new_id = drops.device }, .{ .object = d.seat } });
    d.flush();
}

pub fn deinit(drops: *Drops) void {
    if (drops.reading) |r| drops.close(r);
}

fn onDevice(drops: *Drops, e: client.Event) void {
    const d = drops.display;
    var r = e.reader();
    switch (e.opcode) {
        device_event.data_offer => {
            drops.announced = .{ .id = r.uint() };
            d.on(drops.announced.id, client.handler(Drops, drops, onOffer));
        },
        device_event.enter => {
            const serial = r.uint();
            const surface = r.uint();
            const at: nanoui.ui.Point = .{ .x = @floatCast(r.fixed()), .y = @floatCast(r.fixed()) };
            const id = r.uint();
            drops.over = if (id == drops.announced.id) drops.announced else .{ .id = id };
            drops.announced = .{};
            if (id == 0) return;
            const wanted = drops.over.files and surface == drops.window.wl_surface;
            drops.over.files = wanted;
            d.request(id, offer_request.accept, &.{ .{ .uint = serial }, .{ .string = if (wanted) file_list else null } });
            const action: u32 = if (wanted) offer_request.copy else 0;
            d.request(id, offer_request.set_actions, &.{ .{ .uint = action }, .{ .uint = action } });
            d.flush();
            if (wanted) drops.dragAt(at);
        },
        device_event.leave => {
            const had = drops.over;
            drops.over = .{};
            if (had.id != 0) d.request(had.id, offer_request.destroy, &.{});
            if (had.files) drops.dragAt(null);
        },
        device_event.motion => {
            _ = r.uint();
            const at: nanoui.ui.Point = .{ .x = @floatCast(r.fixed()), .y = @floatCast(r.fixed()) };
            if (drops.over.files) drops.dragAt(at);
        },
        device_event.drop => if (drops.over.files) drops.receive(),
        // The clipboard, which nanoui reads itself.
        device_event.selection => {
            const id = r.uint();
            if (id != 0) d.request(id, offer_request.destroy, &.{});
            drops.announced = .{};
        },
        else => {},
    }
}

fn onOffer(drops: *Drops, e: client.Event) void {
    if (e.opcode != offer_request.event.offer or e.object != drops.announced.id) return;
    var r = e.reader();
    if (std.mem.eql(u8, r.string() orelse return, file_list)) drops.announced.files = true;
}

fn dragAt(drops: *Drops, at: ?nanoui.ui.Point) void {
    const surface = drops.window.surface orelse return;
    if (at) |p| drops.at = p;
    surface.ctx.input.drag_over = at;
    surface.requestFrame();
}

fn receive(drops: *Drops) void {
    const offer = drops.over.id;
    drops.over = .{};
    drops.dragAt(null);
    if (drops.reading) |old| drops.close(old);
    drops.startReading(offer) catch |e| {
        std.log.warn("drop: {t}", .{e});
        drops.display.request(offer, offer_request.destroy, &.{});
        drops.display.flush();
    };
}

fn startReading(drops: *Drops, offer: u32) !void {
    const fds = try pipe();
    errdefer _ = linux.close(fds[0]);
    drops.display.request(offer, offer_request.receive, &.{ .{ .string = file_list }, .{ .fd = fds[1] } });
    drops.display.flush();
    _ = linux.close(fds[1]);
    const r = try drops.gpa.create(Reading);
    errdefer drops.gpa.destroy(r);
    r.* = .{ .drops = drops, .offer = offer, .at = drops.at, .fd = fds[0] };
    r.watch = try nanoui.fdwatch.readable(r.fd, r, onReadable);
    drops.reading = r;
}

/// Only the first end, the one read here, doesn't wait: the other app writes
/// to the second as to any other, and may give up on one that is full.
fn pipe() ![2]linux.fd_t {
    var fds: [2]linux.fd_t = undefined;
    if (linux.errno(linux.pipe2(&fds, .{ .CLOEXEC = true })) != .SUCCESS) return error.NoPipe;
    errdefer for (fds) |fd| {
        _ = linux.close(fd);
    };
    const flags: u32 = @bitCast(linux.O{ .NONBLOCK = true });
    if (linux.errno(linux.fcntl(fds[0], linux.F.SETFL, flags)) != .SUCCESS) return error.NoPipe;
    return fds;
}

fn onReadable(ctx: ?*anyopaque) callconv(.c) void {
    const r: *Reading = @ptrCast(@alignCast(ctx));
    const drops = r.drops;
    var buf: [4096]u8 = undefined;
    while (true) {
        const rc = linux.read(r.fd, &buf, buf.len);
        switch (linux.errno(rc)) {
            .SUCCESS => {},
            .INTR => continue,
            .AGAIN => return,
            else => return drops.close(r),
        }
        if (rc == 0) break;
        if (r.text.items.len + rc > max_bytes) return drops.close(r);
        r.text.appendSlice(drops.gpa, buf[0..rc]) catch return drops.close(r);
    }
    drops.display.request(r.offer, offer_request.finish, &.{});
    drops.deliver(r);
    drops.close(r);
}

fn deliver(drops: *Drops, r: *Reading) void {
    const surface = drops.window.surface orelse return;
    var links: std.ArrayList([]const u8) = .empty;
    defer links.deinit(drops.gpa);
    var it = core.uri.lines(r.text.items);
    while (it.next()) |link| links.append(drops.gpa, link) catch return;
    surface.ctx.input.drop = .{ .point = r.at, .urls = links.items, .text = "" };
    surface.frame();
    surface.ctx.input.drop = null;
}

fn close(drops: *Drops, r: *Reading) void {
    r.watch.cancel();
    _ = linux.close(r.fd);
    drops.display.request(r.offer, offer_request.destroy, &.{});
    drops.display.flush();
    r.text.deinit(drops.gpa);
    drops.reading = null;
    drops.gpa.destroy(r);
}

test "the app files are dropped from can write as many as it likes" {
    const fds = try pipe();
    defer for (fds) |fd| {
        _ = linux.close(fd);
    };
    for (fds, [_]bool{ true, false }) |fd, waits_not| {
        const flags: linux.O = @bitCast(@as(u32, @intCast(linux.fcntl(fd, linux.F.GETFL, 0))));
        try std.testing.expectEqual(waits_not, flags.NONBLOCK);
    }
}

const std = @import("std");
const Fixture = @import("Fixture.zig");

/// A web server with one film, the clip with much more behind it than anybody
/// needs. It counts what is fetched.
const FilmServer = @This();

const io = std.testing.io;
const behind = 16 << 20;

film: []const u8,
listener: std.Io.net.Server,
fetched: std.atomic.Value(usize) = .init(0),
work: std.Io.Group = .init,

/// `s` must stay where it is until `deinit`.
pub fn init(s: *FilmServer) !void {
    const film = try std.Io.Dir.cwd().readFileAlloc(io, Fixture.clip, std.testing.allocator, .limited(1 << 20));
    errdefer std.testing.allocator.free(film);
    const here: std.Io.net.IpAddress = .{ .ip4 = .loopback(0) };
    s.* = .{ .film = film, .listener = try here.listen(io, .{}) };
    errdefer s.listener.deinit(io);
    // What waits on this side would count as fetched.
    try std.posix.setsockopt(s.listener.socket.handle, std.posix.SOL.SOCKET, std.posix.SO.SNDBUF, std.mem.asBytes(&@as(c_int, 16 << 10)));
    try s.work.concurrent(io, accept, .{s});
}

pub fn deinit(s: *FilmServer) void {
    s.work.cancel(io);
    s.listener.deinit(io);
    std.testing.allocator.free(s.film);
}

pub fn link(s: *const FilmServer, buf: []u8) ![]const u8 {
    return std.fmt.bufPrint(buf, "http://127.0.0.1:{d}/film.mkv", .{s.listener.socket.address.getPort()});
}

/// All that was fetched, once nothing more has been for a while.
pub fn settled(s: *const FilmServer) !usize {
    var last: usize = 0;
    var quiet: usize = 0;
    for (0..500) |_| {
        try io.sleep(.fromMilliseconds(10), .awake);
        const now = s.fetched.load(.monotonic);
        quiet = if (now == last) quiet + 1 else 0;
        last = now;
        if (quiet == 20) return now;
    }
    return error.NeverSettles;
}

fn accept(s: *FilmServer) std.Io.Cancelable!void {
    while (true) {
        const stream = s.listener.accept(io) catch |e| return if (e == error.Canceled) error.Canceled;
        s.work.concurrent(io, serve, .{ s, stream }) catch return stream.close(io);
    }
}

/// Until the other side has had enough.
fn serve(s: *FilmServer, stream: std.Io.net.Stream) void {
    defer stream.close(io);
    var in: [4096]u8 = undefined;
    var out: [4096]u8 = undefined;
    var reader = stream.reader(io, &in);
    var writer = stream.writer(io, &out);
    while (s.answer(&reader.interface, &writer.interface)) {} else |_| {}
}

fn answer(s: *FilmServer, in: *std.Io.Reader, out: *std.Io.Writer) !void {
    var from: usize = 0;
    while (true) {
        const line = std.mem.trimEnd(u8, try in.takeDelimiterInclusive('\n'), "\r\n");
        if (line.len == 0) break;
        const range = "range: bytes=";
        if (std.ascii.startsWithIgnoreCase(line, range)) from = try std.fmt.parseInt(usize, std.mem.sliceTo(line[range.len..], '-'), 10);
    }

    const size = s.film.len + behind;
    if (from >= size) return error.NotThere;
    try out.print("HTTP/1.1 206 Partial Content\r\nContent-Range: bytes {d}-{d}/{d}\r\nContent-Length: {d}\r\n\r\n", .{ from, size - 1, size, size - from });
    while (from < size) {
        const n = @min(4096, size - from);
        for (from..from + n) |at| try out.writeByte(if (at < s.film.len) s.film[at] else 0);
        try out.flush();
        _ = s.fetched.fetchAdd(n, .monotonic);
        from += n;
    }
}

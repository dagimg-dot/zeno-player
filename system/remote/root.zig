const std = @import("std");
const builtin = @import("builtin");
const core = @import("zeno-core");
const clock = @import("../clock.zig");
const Monitor = @import("../Monitor.zig");

const platform = switch (builtin.os.tag) {
    .linux => @import("linux/root.zig"),
    else => @import("dummy/root.zig"),
};

/// The desktop's hold on the player: media keys, the buttons of headphones,
/// the player in its panel. It listens on a thread of its own, and what is
/// asked waits here for the main one.
pub const Remote = struct {
    pub const Facts = @import("Facts.zig");

    pub const Request = union(enum) {
        play,
        pause,
        toggle,
        stop,
        next,
        previous,
        /// Seconds from the start.
        go_to: f64,
        /// Times the usual one.
        set_speed: f64,
        /// 0 to 1.
        set_volume: f64,
        set_full_screen: bool,
        open: Facts.Path,
        quit,
    };

    /// A time this far from where it is taken to be was jumped to. Seconds.
    const jump = 1;

    gpa: std.mem.Allocator,
    /// Run on the thread when there is something for `next`.
    asked: core.Callback,
    /// The MIME types of what can be opened, with semicolons between.
    media_types: []const u8,
    link: platform.Link,
    thread: std.Thread,

    /// Guards all below.
    monitor: Monitor,
    facts: Facts = .{},
    told_at: f64 = 0,
    /// Where the desktop takes playback to be at `told_at`: it hears of jumps
    /// only, and counts on from them by itself.
    believed: f64 = 0,
    news: News = .{},
    requests: [16]Request = undefined,
    waiting: usize = 0,

    pub const News = struct { changed: bool = false, jumped: bool = false, closing: bool = false };

    pub fn start(gpa: std.mem.Allocator, io: std.Io, media_types: []const u8, asked: core.Callback) !*Remote {
        const r = try gpa.create(Remote);
        errdefer gpa.destroy(r);
        r.* = .{ .gpa = gpa, .asked = asked, .media_types = media_types, .link = try .init(), .thread = undefined, .monitor = .{ .io = io } };
        errdefer r.link.deinit();
        r.thread = try std.Thread.spawn(.{ .stack_size = 1 << 20 }, serve, .{r});
        return r;
    }

    pub fn end(r: *Remote) void {
        r.monitor.lock();
        r.news.closing = true;
        r.monitor.unlock();
        r.link.wake();
        r.thread.join();
        r.link.deinit();
        r.gpa.destroy(r);
    }

    fn serve(r: *Remote) void {
        r.link.serve(r) catch |e| std.log.warn("media keys: {t}", .{e});
    }

    /// To be called whenever anything may have changed: the desktop hears of
    /// it only when something did.
    pub fn tell(r: *Remote, facts: Facts) void {
        const at = clock.now(r.monitor.io);
        r.monitor.lock();
        const changed = facts.differs(r.facts);
        // A file is taken to begin at its start.
        const believed = if (facts.file == r.facts.file) r.facts.timeAfter(r.believed, at - r.told_at) else 0;
        const jumped = facts.state != .stopped and @abs(facts.time - believed) > jump;
        r.believed = if (jumped) facts.time else believed;
        r.facts = facts;
        r.told_at = at;
        r.news.changed = r.news.changed or changed;
        r.news.jumped = r.news.jumped or jumped;
        r.monitor.unlock();
        if (changed or jumped) r.link.wake();
    }

    /// The next thing asked for, in order.
    pub fn next(r: *Remote) ?Request {
        r.monitor.lock();
        defer r.monitor.unlock();
        if (r.waiting == 0) return null;
        const first = r.requests[0];
        r.waiting -= 1;
        @memmove(r.requests[0..r.waiting], r.requests[1..][0..r.waiting]);
        return first;
    }

    /// For the thread. More than fit are nobody's key presses: they are lost.
    pub fn ask(r: *Remote, request: Request) void {
        {
            r.monitor.lock();
            defer r.monitor.unlock();
            if (r.waiting == r.requests.len) return;
            r.requests[r.waiting] = request;
            r.waiting += 1;
        }
        r.asked.run();
    }

    /// For the thread: how things are at this moment.
    pub fn now(r: *Remote) Facts {
        r.monitor.lock();
        defer r.monitor.unlock();
        var facts = r.facts;
        facts.time = facts.timeAfter(facts.time, clock.now(r.monitor.io) - r.told_at);
        return facts;
    }

    /// For the thread: what there is to announce, once.
    pub fn takeNews(r: *Remote) News {
        r.monitor.lock();
        defer r.monitor.unlock();
        defer r.news = .{ .closing = r.news.closing };
        return r.news;
    }
};

test {
    _ = Remote.Facts;
    std.testing.refAllDecls(platform);
}

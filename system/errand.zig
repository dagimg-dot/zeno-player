const std = @import("std");
const core = @import("zeno-core");
const Monitor = @import("Monitor.zig");

/// Seconds. So long the main thread may wait for an answer: nobody sees it, and
/// a disk of the computer's own has answered by then, so all goes on in one go.
pub const moment = 0.03;

/// Something asked of a drive, on a thread of its own: one that is far away,
/// or gone, answers when it likes. Nobody waits for that thread, not even on
/// quitting.
///
/// `Task` is what is asked and what was found so far, and its `run` does it.
pub fn Errand(comptime Task: type) type {
    return struct {
        const Self = @This();

        gpa: std.mem.Allocator,
        /// The task's own memory, for the thread once it runs.
        arena: std.heap.ArenaAllocator,
        /// Guards what the task tells of, and all below but the last two.
        monitor: Monitor,
        task: Task,
        news: ?core.Callback = null,
        running: bool = false,
        failed: bool = false,
        dropped: std.atomic.Value(bool) = .init(false),
        /// The one who asked, and the thread. The last to let go cleans up,
        /// for a thread is busy with a lock a moment longer than it holds it.
        holders: std.atomic.Value(u8) = .init(1),

        /// `gpa` must be safe to use from any thread, and outlive the app.
        pub fn create(gpa: std.mem.Allocator, io: std.Io, task: Task) error{OutOfMemory}!*Self {
            const e = try gpa.create(Self);
            e.* = .{ .gpa = gpa, .arena = .init(gpa), .monitor = .{ .io = io }, .task = task };
            return e;
        }

        /// `news` is run on the thread when there is something to take.
        /// Without it, or without a thread to be had, all is done on return.
        pub fn start(e: *Self, news: ?core.Callback) void {
            e.running = true;
            if (news) |callback| {
                e.news = callback;
                e.holders.store(2, .monotonic);
                if (std.Thread.spawn(.{}, workAside, .{e})) |thread| return thread.detach() else |_| {}
                e.holders.store(1, .monotonic);
            }
            e.work();
        }

        fn workAside(e: *Self) void {
            e.work();
            e.letGo();
        }

        fn work(e: *Self) void {
            const done = if (e.task.run(e)) true else |_| false;
            e.monitor.lock();
            defer e.monitor.unlock();
            e.running = false;
            e.failed = !done;
            e.monitor.signal();
            e.tell();
        }

        /// By the task, with the lock held, so that nothing is told once it
        /// was dropped.
        pub fn tell(e: *Self) void {
            if (e.isDropped()) return;
            if (e.news) |news| news.run();
        }

        /// By the one who asked, until it has ended, but no longer than this.
        pub fn waitFor(e: *Self, seconds: f64) void {
            e.monitor.lock();
            defer e.monitor.unlock();
            while (e.running) if (!e.monitor.waitFor(seconds)) return;
        }

        /// Whether it is the one who asked who may look at the task now.
        pub fn hasEnded(e: *Self) bool {
            e.monitor.lock();
            defer e.monitor.unlock();
            return !e.running;
        }

        pub fn isDropped(e: *const Self) bool {
            return e.dropped.load(.acquire);
        }

        /// By the one who asked, who is done with it or wants no more of it.
        pub fn drop(e: *Self) void {
            {
                e.monitor.lock();
                defer e.monitor.unlock();
                e.dropped.store(true, .release);
            }
            e.letGo();
        }

        fn letGo(e: *Self) void {
            if (e.holders.fetchSub(1, .acq_rel) > 1) return;
            const gpa = e.gpa;
            e.arena.deinit();
            gpa.destroy(e);
        }
    };
}

const testing = std.testing;
const TestDrive = @import("TestDrive.zig");

/// Opens one folder.
const Knock = struct {
    path: []const u8,
    there: bool = false,

    fn run(knock: *Knock, e: *Errand(Knock)) error{OutOfMemory}!void {
        _ = try e.arena.allocator().alloc(u8, 100);
        var dir = std.Io.Dir.cwd().openDir(e.monitor.io, knock.path, .{}) catch return;
        dir.close(e.monitor.io);
        knock.there = true;
    }
};

const Told = struct {
    times: std.atomic.Value(u32) = .init(0),

    fn tell(told: *Told) void {
        _ = told.times.fetchAdd(1, .acq_rel);
    }
};

test "whoever asks a drive goes on, and is told once it answers" {
    var drive: TestDrive = undefined;
    drive.init(".");
    defer drive.deinit();
    var told: Told = .{};
    const e: *Errand(Knock) = try .create(drive.allocator(), drive.io(), .{ .path = "." });
    defer e.drop();
    e.start(.of(&told, Told.tell));
    try drive.waitForQuestions(1);
    try testing.expectEqual(0, told.times.load(.acquire));

    drive.answer(1);
    try TestDrive.waitFor(&told.times, 1);
    e.monitor.lock();
    defer e.monitor.unlock();
    try testing.expect(e.task.there and !e.running and !e.failed);
}

test "whoever waits a moment has a quick answer, and goes on without a slow one" {
    var drive: TestDrive = undefined;
    drive.init(".");
    defer drive.deinit();
    var told: Told = .{};
    const slow: *Errand(Knock) = try .create(drive.allocator(), drive.io(), .{ .path = "." });
    defer slow.drop();
    slow.start(.of(&told, Told.tell));
    slow.waitFor(moment);
    try testing.expect(!slow.hasEnded());

    drive.answerAll();
    // Far longer than it takes, or a busy machine would fail this.
    slow.waitFor(TestDrive.patience);
    try testing.expect(slow.hasEnded() and slow.task.there);
}

test "an errand dropped before its answer tells nothing, and cleans up after itself" {
    var drive: TestDrive = undefined;
    drive.init(".");
    // Fails when anything is left behind.
    defer drive.deinit();
    var told: Told = .{};
    const e: *Errand(Knock) = try .create(drive.allocator(), drive.io(), .{ .path = "." });
    e.start(.of(&told, Told.tell));
    try drive.waitForQuestions(1);
    e.drop();
    drive.answer(1);
    try drive.waitUntilIdle();
    try testing.expectEqual(0, told.times.load(.acquire));
}

test "an errand dropped while its thread lets go of the lock is there until it has" {
    const Held = struct {
        var drive: TestDrive = undefined;
        var errand: *Errand(Knock) = undefined;
        var told: std.atomic.Value(u32) = .init(0);
        var dropped: std.atomic.Value(u32) = .init(0);
        var woke: std.atomic.Value(u32) = .init(0);
        var still_there = false;

        /// With the lock held, until the other thread wants it.
        fn tell(_: *u8) void {
            told.store(1, .release);
            for (0..TestDrive.patience * 1000) |_| {
                if (errand.monitor.mutex.state.load(.monotonic) == .contended) return;
                testing.io.sleep(.fromMilliseconds(1), .awake) catch return;
            }
        }

        /// The last thing the thread does to a lock. The one it wakes gets as
        /// far as it can.
        fn wake(userdata: ?*anyopaque, ptr: *const u32, waiters: u32) void {
            testing.io.vtable.futexWake(userdata, ptr, waiters);
            if (std.Thread.getCurrentId() == drive.main_thread) return;
            TestDrive.waitFor(&dropped, 1) catch return;
            still_there = drive.isInUse();
            woke.store(1, .release);
        }
    };
    var nobody: u8 = 0;
    Held.drive.init(".");
    Held.drive.vtable.futexWake = Held.wake;
    defer Held.drive.deinit();
    Held.errand = try .create(Held.drive.allocator(), Held.drive.io(), .{ .path = "." });
    Held.errand.start(.of(&nobody, Held.tell));
    Held.drive.answer(1);
    try TestDrive.waitFor(&Held.told, 1);

    Held.errand.drop();
    Held.dropped.store(1, .release);
    try TestDrive.waitFor(&Held.woke, 1);
    try testing.expect(Held.still_there);
}

test "with nobody to tell it is done at once, and running out of memory is told of" {
    const io = testing.io;
    const e: *Errand(Knock) = try .create(testing.allocator, io, .{ .path = "." });
    e.start(null);
    try testing.expect(e.task.there and !e.running);
    e.drop();

    var short: std.testing.FailingAllocator = .init(testing.allocator, .{ .fail_index = 1 });
    const poor: *Errand(Knock) = try .create(short.allocator(), io, .{ .path = "." });
    defer poor.drop();
    poor.start(null);
    try testing.expect(poor.failed and !poor.running);
}

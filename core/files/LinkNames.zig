const std = @import("std");
const media = @import("media.zig");
const uri = @import("uri.zig");
const Text = @import("../text.zig").Text;

/// What links are called. A link to a page says little of the video on it, so
/// what the page or a playlist says is kept here.
const LinkNames = @This();

/// A line or two is all there is room for anywhere.
pub const Name = Text(255);

const Known = struct {
    name: []const u8,
    /// By more than the link itself.
    told: bool,
};

gpa: std.mem.Allocator,
known: std.StringHashMapUnmanaged(Known) = .empty,

pub fn init(gpa: std.mem.Allocator) LinkNames {
    return .{ .gpa = gpa };
}

pub fn deinit(n: *LinkNames) void {
    var it = n.known.iterator();
    while (it.next()) |entry| {
        n.gpa.free(entry.key_ptr.*);
        n.gpa.free(entry.value_ptr.name);
    }
    n.known.deinit(n.gpa);
}

/// The name of any file or link. It lasts until more is learnt of the same.
pub fn of(n: *const LinkNames, path: []const u8) []const u8 {
    return if (n.known.get(path)) |known| known.name else media.title(path);
}

/// Null when only the link itself says what it is.
pub fn told(n: *const LinkNames, link: []const u8) ?[]const u8 {
    const known = n.known.get(link) orelse return null;
    return if (known.told) known.name else null;
}

/// The first name told stays: whoever made a playlist knows best what is in
/// it. False when nothing changed.
pub fn learn(n: *LinkNames, link: []const u8, name: []const u8) error{OutOfMemory}!bool {
    if (n.told(link) != null) return false;
    return n.put(link, name, true);
}

/// Takes from the link what can be read in it: "My%20Film" is "My Film".
pub fn read(n: *LinkNames, link: []const u8) error{OutOfMemory}!void {
    if (!uri.isLink(link) or n.known.contains(link)) return;
    const written = media.title(link);
    if (std.mem.indexOfScalar(u8, written, '%') == null) return;
    const name = try n.gpa.dupe(u8, written);
    defer n.gpa.free(name);
    _ = try n.put(link, std.Uri.percentDecodeInPlace(name), false);
}

fn put(n: *LinkNames, link: []const u8, name: []const u8, is_told: bool) error{OutOfMemory}!bool {
    if (!std.unicode.utf8ValidateSlice(name)) return false;
    // Whoever named it may have written anything, and it is to fit in a line.
    var line: Name = .init(std.mem.trim(u8, name, &std.ascii.whitespace));
    for (line.buf[0..line.len]) |*ch| if (std.ascii.isControl(ch.*)) {
        ch.* = ' ';
    };
    if (line.len == 0) return false;

    const own = try n.gpa.dupe(u8, line.slice());
    errdefer n.gpa.free(own);
    try n.known.ensureUnusedCapacity(n.gpa, 1);
    const entry = n.known.getOrPutAssumeCapacity(link);
    if (entry.found_existing) n.gpa.free(entry.value_ptr.name) else entry.key_ptr.* = n.gpa.dupe(u8, link) catch |e| {
        n.known.removeByPtr(entry.key_ptr);
        return e;
    };
    entry.value_ptr.* = .{ .name = own, .told = is_told };
    return true;
}

const testing = std.testing;

test "a page is called what it says it is, and the first to say so is believed" {
    var n: LinkNames = .init(testing.allocator);
    defer n.deinit();
    const page = "https://www.youtube.com/watch?v=abc";
    try testing.expectEqualStrings("youtube.com/watch?v=abc", n.of(page));
    try testing.expectEqual(null, n.told(page));
    try testing.expect(try n.learn(page, " The General\n(1926) "));
    try testing.expectEqualStrings("The General (1926)", n.of(page));
    try testing.expect(!try n.learn(page, "Something else"));
    try testing.expectEqualStrings("The General (1926)", n.told(page).?);
    try testing.expectEqualStrings("Film", n.of("/v/Film.mkv"));
}

test "a name in a link is read, until a better one is told" {
    var n: LinkNames = .init(testing.allocator);
    defer n.deinit();
    const film = "https://example.com/%E1%8D%8A%E1%88%8D%E1%88%9D%201.mkv?key=a%20b";
    try n.read(film);
    try testing.expectEqualStrings("ፊልም 1", n.of(film));
    try testing.expectEqual(null, n.told(film));
    try testing.expect(try n.learn(film, "The film"));
    try n.read(film);
    try testing.expectEqualStrings("The film", n.of(film));
}

test "a name nobody could read is not taken" {
    var n: LinkNames = .init(testing.allocator);
    defer n.deinit();
    for ([_][]const u8{ "", " \n", "\xff\xfe" }) |name| try testing.expect(!try n.learn("https://example.com/a", name));
    try n.read("https://example.com/%ff.mkv");
    try testing.expectEqualStrings("%ff", n.of("https://example.com/%ff.mkv"));
    try testing.expect(try n.learn("https://example.com/a", &@as([400]u8, @splat('a'))));
    try testing.expectEqual(255, n.of("https://example.com/a").len);
}

test "without memory for a name the old one stays" {
    try testing.checkAllAllocationFailures(testing.allocator, struct {
        fn run(gpa: std.mem.Allocator) !void {
            var n: LinkNames = .init(gpa);
            defer n.deinit();
            const link = "https://example.com/a%20b.mkv";
            try n.read(link);
            errdefer testing.expectEqualStrings("a b", n.of(link)) catch unreachable;
            _ = try n.learn(link, "Name");
        }
    }.run, .{});
}

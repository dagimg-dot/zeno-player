const std = @import("std");

/// Where someone has been, to go back to and forward again: the last
/// `capacity` places, and which of them is shown.
pub fn History(comptime Place: type, comptime capacity: usize) type {
    return struct {
        places: [capacity]Place,
        len: usize = 1,
        at: usize = 0,

        const Self = @This();

        pub fn init(first: Place) Self {
            var h: Self = .{ .places = undefined };
            h.places[0] = first;
            return h;
        }

        pub fn current(h: *const Self) Place {
            return h.places[h.at];
        }

        /// What lay ahead is forgotten, as in a browser.
        pub fn visit(h: *Self, place: Place) void {
            if (std.meta.eql(place, h.current())) return;
            if (h.at + 1 == capacity) {
                @memmove(h.places[0 .. capacity - 1], h.places[1..]);
                h.at -= 1;
            }
            h.at += 1;
            h.places[h.at] = place;
            h.len = h.at + 1;
        }

        pub fn canGoBack(h: *const Self) bool {
            return h.at > 0;
        }

        pub fn canGoForward(h: *const Self) bool {
            return h.at + 1 < h.len;
        }

        pub fn back(h: *Self) void {
            h.at -|= 1;
        }

        pub fn forward(h: *Self) void {
            if (h.canGoForward()) h.at += 1;
        }
    };
}

test "back and forward go where one has been, until a new way is taken" {
    var h: History(u8, 8) = .init('a');
    try std.testing.expect(!h.canGoBack() and !h.canGoForward());
    h.visit('b');
    h.visit('b');
    h.visit('c');
    h.back();
    h.back();
    try std.testing.expectEqual('a', h.current());
    h.back();
    try std.testing.expectEqual('a', h.current());
    h.forward();
    try std.testing.expectEqual('b', h.current());
    h.visit('d');
    try std.testing.expect(!h.canGoForward());
    h.forward();
    try std.testing.expectEqual('d', h.current());
    h.back();
    try std.testing.expectEqual('b', h.current());
}

test "only the last places are kept" {
    var h: History(u8, 3) = .init('a');
    for ("bcde") |place| h.visit(place);
    try std.testing.expectEqual('e', h.current());
    h.back();
    h.back();
    try std.testing.expectEqual('c', h.current());
    try std.testing.expect(!h.canGoBack());
}

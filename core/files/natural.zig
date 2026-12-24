const std = @import("std");

pub fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return order(a, b) == .lt;
}

pub fn order(a: []const u8, b: []const u8) std.math.Order {
    var i: usize = 0;
    var j: usize = 0;
    while (i < a.len and j < b.len) {
        if (std.ascii.isDigit(a[i]) and std.ascii.isDigit(b[j])) {
            const x = digits(a[i..]);
            const y = digits(b[j..]);
            switch (compareNumbers(x, y)) {
                .eq => {},
                else => |o| return o,
            }
            i += x.len;
            j += y.len;
            continue;
        }
        const o = std.math.order(rank(a[i]), rank(b[j]));
        if (o != .eq) return o;
        i += 1;
        j += 1;
    }
    const rest = std.math.order(a.len - i, b.len - j);
    // Names that differ only in case or leading zeros still need one order.
    return if (rest != .eq) rest else std.mem.order(u8, a, b);
}

/// A folder's end sorts before any character, so "a/z" precedes "a b/c".
fn rank(ch: u8) u8 {
    return if (ch == '/') 0 else std.ascii.toLower(ch);
}

fn digits(text: []const u8) []const u8 {
    for (text, 0..) |ch, i| if (!std.ascii.isDigit(ch)) return text[0..i];
    return text;
}

/// By value, whatever the length: a number in a file name may not fit an integer.
fn compareNumbers(a: []const u8, b: []const u8) std.math.Order {
    const x = std.mem.trimStart(u8, a, "0");
    const y = std.mem.trimStart(u8, b, "0");
    if (x.len != y.len) return std.math.order(x.len, y.len);
    return std.mem.order(u8, x, y);
}

test "numbers sort by value, not by digit" {
    var names = [_][]const u8{ "E10.mkv", "E2.mkv", "E1.mkv", "E02b.mkv" };
    std.mem.sort([]const u8, &names, {}, lessThan);
    try std.testing.expectEqualDeep(&[_][]const u8{ "E1.mkv", "E2.mkv", "E02b.mkv", "E10.mkv" }, &names);
}

test "case doesn't separate names, and folders stay together" {
    var names = [_][]const u8{ "/v/b.mkv", "/v/S2/e1.mkv", "/v/A.mkv", "/v/S1/e2.mkv", "/v/S1/e1.mkv", "/v/S1 extra/e0.mkv" };
    std.mem.sort([]const u8, &names, {}, lessThan);
    try std.testing.expectEqualDeep(&[_][]const u8{ "/v/A.mkv", "/v/b.mkv", "/v/S1/e1.mkv", "/v/S1/e2.mkv", "/v/S1 extra/e0.mkv", "/v/S2/e1.mkv" }, &names);
}

test "a number too long for an integer still compares" {
    try std.testing.expectEqual(.lt, order("a99999999999999999999999998", "a99999999999999999999999999"));
}

test "different names are never equal, so the order is the same every time" {
    try std.testing.expect(order("a01", "a1") != .eq);
    try std.testing.expect(order("A", "a") != .eq);
    try std.testing.expectEqual(.eq, order("a1", "a1"));
}

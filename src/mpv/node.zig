const std = @import("std");
const c = @import("c.zig");

pub fn items(node: *const c.Node) []const c.Node {
    if (node.format != .node_array) return &.{};
    const list = node.u.list;
    const n = std.math.cast(usize, list.len) orelse return &.{};
    return if (n == 0) &.{} else list.values[0..n];
}

/// A key that is missing, or of another type, reads as empty.
pub const Map = struct {
    keys: []const [*:0]const u8,
    values: []const c.Node,

    pub fn of(node: *const c.Node) ?Map {
        if (node.format != .node_map) return null;
        const list = node.u.list;
        const n = std.math.cast(usize, list.len) orelse return null;
        if (n == 0) return null;
        return .{ .keys = list.keys[0..n], .values = list.values[0..n] };
    }

    fn get(m: Map, key: []const u8, format: c.Format) ?*const c.Node {
        for (m.keys, m.values) |k, *v|
            if (v.format == format and std.mem.eql(u8, std.mem.span(k), key)) return v;
        return null;
    }

    pub fn text(m: Map, key: []const u8) []const u8 {
        return std.mem.span((m.get(key, .string) orelse return "").u.string);
    }

    pub fn int(m: Map, key: []const u8) i64 {
        return (m.get(key, .int64) orelse return 0).u.int64;
    }

    pub fn double(m: Map, key: []const u8) f64 {
        return (m.get(key, .double) orelse return 0).u.double;
    }

    pub fn flag(m: Map, key: []const u8) bool {
        return (m.get(key, .flag) orelse return false).u.flag != 0;
    }
};

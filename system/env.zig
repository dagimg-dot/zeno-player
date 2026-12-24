const std = @import("std");

/// Null when the variable is unset or empty.
pub fn get(name: [:0]const u8) ?[:0]const u8 {
    const value = std.mem.span(std.c.getenv(name.ptr) orelse return null);
    return if (value.len == 0) null else value;
}

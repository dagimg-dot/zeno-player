const std = @import("std");
const power = @import("../root.zig");

pub fn obey(_: std.Io, _: power.Order) power.Answer {
    return .no;
}

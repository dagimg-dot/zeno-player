//! mpv's careful way of scaling keeps several copies of the picture on the
//! GPU, some 400 MB for a 4K one. That one is nearly always shrunk, where the
//! plain way looks the same.
const Option = @import("../option.zig").Option;

pub const Way = enum { careful, plain };

const widest_careful = 2560;

pub fn wayFor(width: i64) Way {
    return if (width > widest_careful) .plain else .careful;
}

/// All of the plain ones are needed: mpv makes no copies only when none of
/// its scaling wants one. The careful ones are mpv's defaults.
pub fn options(way: Way) *const [6]Option {
    return switch (way) {
        .careful => &.{
            .{ "scale", "lanczos" },           .{ "dscale", "hermite" },         .{ "cscale", "" },
            .{ "correct-downscaling", "yes" }, .{ "linear-downscaling", "yes" }, .{ "sigmoid-upscaling", "yes" },
        },
        .plain => &.{
            .{ "scale", "bilinear" },         .{ "dscale", "bilinear" },       .{ "cscale", "bilinear" },
            .{ "correct-downscaling", "no" }, .{ "linear-downscaling", "no" }, .{ "sigmoid-upscaling", "no" },
        },
    };
}

test "only pictures larger than most screens are scaled the plain way" {
    const expectEqual = @import("std").testing.expectEqual;
    try expectEqual(.careful, wayFor(0));
    try expectEqual(.careful, wayFor(1920));
    try expectEqual(.careful, wayFor(2560));
    try expectEqual(.plain, wayFor(3840));
}

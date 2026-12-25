const std = @import("std");
const Font = @import("../Font.zig");

pub const available = false;

pub const Catalog = struct {
    pub fn read() Catalog {
        return .{};
    }

    pub fn deinit(catalog: *Catalog) void {
        _ = catalog;
    }

    pub fn holding(catalog: *const Catalog, char: u21) Fonts {
        _ = .{ catalog, char };
        return .{};
    }

    pub fn families(catalog: *const Catalog, arena: std.mem.Allocator) error{OutOfMemory}![]const []const u8 {
        _ = .{ catalog, arena };
        return &.{};
    }

    pub fn facesOf(catalog: *const Catalog, family: []const u8) Faces {
        _ = .{ catalog, family };
        return .{};
    }

    pub const Faces = Fonts;

    pub const Fonts = struct {
        pub fn next(fonts: *Fonts) ?Font {
            _ = fonts;
            return null;
        }

        pub fn weights(fonts: *const Fonts) Faces {
            _ = fonts;
            return .{};
        }
    };
};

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

    pub const Fonts = struct {
        pub fn next(fonts: *Fonts) ?Font {
            _ = fonts;
            return null;
        }
    };
};

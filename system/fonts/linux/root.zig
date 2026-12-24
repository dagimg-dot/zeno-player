const std = @import("std");
const c = @import("fontconfig");
const Font = @import("../Font.zig");

pub const available = true;

pub const Catalog = struct {
    config: ?*c.FcConfig = null,
    /// Best first, each with characters the ones before it lack.
    set: ?*c.FcFontSet = null,

    pub fn read() Catalog {
        const config = c.FcInitLoadConfigAndFonts() orelse return .{};
        return .{ .config = config, .set = sorted(config) };
    }

    pub fn deinit(catalog: *Catalog) void {
        if (catalog.set) |set| c.FcFontSetDestroy(set);
        if (catalog.config) |config| c.FcConfigDestroy(config);
    }

    /// The fonts with `char`, best first.
    pub fn holding(catalog: *const Catalog, char: u21) Fonts {
        const set = catalog.set orelse return .{ .left = &.{}, .char = char };
        return .{ .left = set.fonts[0..@intCast(set.nfont)], .char = char };
    }

    pub const Fonts = struct {
        left: []const ?*c.FcPattern,
        char: u21,

        pub fn next(fonts: *Fonts) ?Font {
            while (fonts.left.len > 0) {
                const pattern = fonts.left[0];
                fonts.left = fonts.left[1..];
                if (holds(pattern, fonts.char)) return describe(pattern) orelse continue;
            }
            return null;
        }
    };
};

fn sorted(config: *c.FcConfig) ?*c.FcFontSet {
    const pattern = c.FcPatternCreate() orelse return null;
    defer c.FcPatternDestroy(pattern);
    _ = c.FcPatternAddString(pattern, c.FC_FAMILY, "sans-serif");
    _ = c.FcPatternAddInteger(pattern, c.FC_WEIGHT, c.FC_WEIGHT_REGULAR);
    _ = c.FcPatternAddBool(pattern, c.FC_COLOR, c.FcFalse);
    _ = c.FcConfigSubstitute(config, pattern, c.FcMatchPattern);
    c.FcDefaultSubstitute(pattern);

    var result: c.FcResult = undefined;
    return c.FcFontSort(config, pattern, c.FcTrue, null, &result);
}

fn holds(pattern: ?*c.FcPattern, char: u21) bool {
    var chars: ?*c.FcCharSet = null;
    if (c.FcPatternGetCharSet(pattern, c.FC_CHARSET, 0, &chars) != c.FcResultMatch) return false;
    return c.FcCharSetHasChar(chars, char) != 0;
}

fn describe(pattern: ?*c.FcPattern) ?Font {
    var file: [*c]c.FcChar8 = undefined;
    if (c.FcPatternGetString(pattern, c.FC_FILE, 0, &file) != c.FcResultMatch) return null;
    var index: c_int = 0;
    _ = c.FcPatternGetInteger(pattern, c.FC_INDEX, 0, &index);

    // The high half names an instance of a variable font.
    return .{ .path = std.mem.span(@as([*:0]const u8, @ptrCast(file))), .index = @intCast(index & 0xffff) };
}

test "a font found for a letter can be opened" {
    var catalog: Catalog = .read();
    defer catalog.deinit();
    var fonts = catalog.holding('a');
    const font = fonts.next() orelse return error.SkipZigTest;
    const file = try std.Io.Dir.cwd().openFile(std.testing.io, font.path, .{});
    file.close(std.testing.io);
}

const std = @import("std");
const c = @import("fontconfig");
const Font = @import("../Font.zig");

pub const available = true;

pub const Catalog = struct {
    config: ?*c.FcConfig = null,
    installed: []const ?*c.FcPattern = &.{},
    /// Best first, each with characters the ones before it lack.
    set: ?*c.FcFontSet = null,

    pub fn read() Catalog {
        const config = c.FcInitLoadConfigAndFonts() orelse return .{};
        return .{ .config = config, .installed = all(config), .set = sorted(config) };
    }

    pub fn deinit(catalog: *Catalog) void {
        if (catalog.set) |set| c.FcFontSetDestroy(set);
        if (catalog.config) |config| c.FcConfigDestroy(config);
    }

    /// The fonts with `char`, best first.
    pub fn holding(catalog: *const Catalog, char: u21) Fonts {
        const set = catalog.set orelse return .{ .left = &.{}, .char = char };
        return .{ .left = set.fonts[0..@intCast(set.nfont)], .char = char, .installed = catalog.installed };
    }

    /// The families a window's texts can be written in, by name; in `arena`.
    pub fn families(catalog: *const Catalog, arena: std.mem.Allocator) error{OutOfMemory}![]const []const u8 {
        var found: std.ArrayList(Family) = .empty;
        for (catalog.installed) |pattern| {
            if (!writes(pattern)) continue;
            const name = familyOf(pattern) orelse continue;
            if (std.unicode.utf8ValidateSlice(name)) try found.append(arena, .of(name, pattern));
        }
        std.mem.sort(Family, found.items, {}, Family.less);
        var names: std.ArrayList([]const u8) = .empty;
        var rest: []const Family = found.items;
        while (rest.len > 0) {
            var family = rest[0];
            while (rest.len > 0 and std.ascii.eqlIgnoreCase(rest[0].name, family.name)) : (rest = rest[1..]) family.add(rest[0]);
            if (family.regular()) try names.append(arena, try arena.dupe(u8, family.name));
        }
        return names.items;
    }

    /// The upright fonts of one of the `families`, one for each weight or more.
    pub fn facesOf(catalog: *const Catalog, family: []const u8) Faces {
        var faces: Faces = .{ .left = catalog.installed, .family = family, .width = std.math.maxInt(c_int) };
        // Its condensed fonts may go by the same name.
        for (faces.left) |pattern| if (faces.isOf(pattern)) {
            if (fromNormal(widthOf(pattern)) < fromNormal(faces.width)) faces.width = widthOf(pattern);
        };
        return faces;
    }

    pub const Faces = struct {
        const none: Faces = .{ .left = &.{}, .family = "", .width = 0 };

        left: []const ?*c.FcPattern,
        family: []const u8,
        width: c_int,
        /// What they are for, if not for all of a window's texts.
        char: ?u21 = null,

        pub fn next(faces: *Faces) ?Font {
            while (faces.left.len > 0) {
                const pattern = faces.left[0];
                faces.left = faces.left[1..];
                if (faces.isOf(pattern) and widthOf(pattern) == faces.width) return describe(pattern) orelse continue;
            }
            return null;
        }

        fn isOf(faces: *const Faces, pattern: ?*c.FcPattern) bool {
            if (!std.ascii.eqlIgnoreCase(familyOf(pattern) orelse return false, faces.family) or isInstance(pattern)) return false;
            return if (faces.char) |char| isPlain(pattern) and holds(pattern, char) else writes(pattern);
        }
    };

    /// How far from a regular weight a family's nearest fonts are.
    const Family = struct {
        name: []const u8,
        /// Of all of them.
        any: u16,
        /// Of those nanoui can draw.
        drawn: u16,

        fn of(name: []const u8, pattern: ?*c.FcPattern) Family {
            const far: u16 = @abs(@as(i16, @intCast(weightOf(pattern))) - 400);
            return .{ .name = name, .any = far, .drawn = if (isInstance(pattern)) std.math.maxInt(u16) else far };
        }

        fn add(family: *Family, other: Family) void {
            family.any = @min(family.any, other.any);
            family.drawn = @min(family.drawn, other.drawn);
        }

        /// Where it has a regular font, nanoui draws that one or one near it.
        fn regular(family: Family) bool {
            return family.drawn <= family.any +| 200;
        }

        fn less(_: void, a: Family, b: Family) bool {
            return std.ascii.lessThanIgnoreCase(a.name, b.name);
        }
    };

    pub const Fonts = struct {
        left: []const ?*c.FcPattern,
        char: u21,
        installed: []const ?*c.FcPattern = &.{},
        /// The one given last.
        last: ?*c.FcPattern = null,

        pub fn next(fonts: *Fonts) ?Font {
            while (fonts.left.len > 0) {
                const pattern = fonts.left[0];
                fonts.left = fonts.left[1..];
                if (!holds(pattern, fonts.char)) continue;
                fonts.last = pattern;
                return describe(pattern) orelse continue;
            }
            return null;
        }

        /// The upright fonts with the character in the family of the one given
        /// last, one for each weight or more. None where it is too large.
        pub fn weights(fonts: *const Fonts) Faces {
            const pattern = fonts.last orelse return .none;
            if (isLarge(pattern)) return .none;
            return .{ .left = fonts.installed, .family = familyOf(pattern) orelse return .none, .width = widthOf(pattern), .char = fonts.char };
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

fn all(config: *c.FcConfig) []const ?*c.FcPattern {
    const set = c.FcConfigGetFonts(config, c.FcSetSystem) orelse return &.{};
    return if (set.*.nfont > 0) set.*.fonts[0..@intCast(set.*.nfont)] else &.{};
}

/// Whether it is upright, with outlines nanoui reads.
fn isPlain(pattern: ?*c.FcPattern) bool {
    // A variable font is there as a whole, and as each weight it names.
    if (boolean(pattern, c.FC_VARIABLE)) return false;
    if (integer(pattern, c.FC_SLANT, c.FC_SLANT_ROMAN) != c.FC_SLANT_ROMAN) return false;
    if (!boolean(pattern, c.FC_OUTLINE) or boolean(pattern, c.FC_COLOR)) return false;
    const format = string(pattern, c.FC_FONTFORMAT, 0) orelse return false;
    return std.mem.eql(u8, format, "TrueType") or std.mem.eql(u8, format, "CFF");
}

/// Whether a window can be written in it: it has all that is on a keyboard.
fn writes(pattern: ?*c.FcPattern) bool {
    if (!isPlain(pattern)) return false;
    var char: u21 = ' ';
    while (char <= '~') : (char += 1) if (!holds(pattern, char)) return false;
    // Zeno's own texts have it, and fonts of signs, which draw those for the
    // letters, don't.
    return holds(pattern, '…');
}

/// A weight of a variable font other than the one nanoui draws it in, which
/// has the first half of the number at 0.
fn isInstance(pattern: ?*c.FcPattern) bool {
    return integer(pattern, c.FC_INDEX, 0) >> 16 != 0;
}

/// In English where it has several, as the font's maker wrote it otherwise.
fn familyOf(pattern: ?*c.FcPattern) ?[]const u8 {
    var i: c_int = 0;
    while (string(pattern, c.FC_FAMILYLANG, i)) |lang| : (i += 1) {
        if (std.mem.eql(u8, lang, "en")) return string(pattern, c.FC_FAMILY, i);
    }
    return string(pattern, c.FC_FAMILY, 0);
}

/// 100 thin, 400 regular, 700 bold.
fn weightOf(pattern: ?*c.FcPattern) u16 {
    return @intCast(std.math.clamp(c.FcWeightToOpenType(integer(pattern, c.FC_WEIGHT, c.FC_WEIGHT_REGULAR)), 1, 1000));
}

/// In percent.
fn widthOf(pattern: ?*c.FcPattern) c_int {
    return integer(pattern, c.FC_WIDTH, c.FC_WIDTH_NORMAL);
}

fn fromNormal(width: c_int) u32 {
    return @abs(width -| c.FC_WIDTH_NORMAL);
}

fn integer(pattern: ?*c.FcPattern, object: [*c]const u8, otherwise: c_int) c_int {
    var value: c_int = undefined;
    return if (c.FcPatternGetInteger(pattern, object, 0, &value) == c.FcResultMatch) value else otherwise;
}

fn boolean(pattern: ?*c.FcPattern, object: [*c]const u8) bool {
    var value: c.FcBool = undefined;
    return c.FcPatternGetBool(pattern, object, 0, &value) == c.FcResultMatch and value == c.FcTrue;
}

fn string(pattern: ?*c.FcPattern, object: [*c]const u8, n: c_int) ?[]const u8 {
    var value: [*c]c.FcChar8 = undefined;
    if (c.FcPatternGetString(pattern, object, n, &value) != c.FcResultMatch) return null;
    return std.mem.span(@as([*:0]const u8, @ptrCast(value)));
}

fn holds(pattern: ?*c.FcPattern, char: u21) bool {
    var chars: ?*c.FcCharSet = null;
    if (c.FcPatternGetCharSet(pattern, c.FC_CHARSET, 0, &chars) != c.FcResultMatch) return false;
    return c.FcCharSetHasChar(chars, char) != 0;
}

/// As Chinese and Japanese ones are: some 20 MB, and nanoui reads files whole.
fn isLarge(pattern: ?*c.FcPattern) bool {
    var chars: ?*c.FcCharSet = null;
    if (c.FcPatternGetCharSet(pattern, c.FC_CHARSET, 0, &chars) != c.FcResultMatch) return false;
    return c.FcCharSetCount(chars) > 10_000;
}

fn describe(pattern: ?*c.FcPattern) ?Font {
    return .{
        .path = string(pattern, c.FC_FILE, 0) orelse return null,
        // The high half names an instance of a variable font.
        .index = @intCast(integer(pattern, c.FC_INDEX, 0) & 0xffff),
        .weight = weightOf(pattern),
    };
}

test "a font found for a letter can be opened" {
    var catalog: Catalog = .read();
    defer catalog.deinit();
    var fonts = catalog.holding('a');
    const font = fonts.next() orelse return error.SkipZigTest;
    const file = try std.Io.Dir.cwd().openFile(std.testing.io, font.path, .{});
    file.close(std.testing.io);
}

test "every family to write in is there once, with a regular font or one near it" {
    var catalog: Catalog = .read();
    defer catalog.deinit();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const families = try catalog.families(arena.allocator());
    if (families.len == 0) return error.SkipZigTest;
    for (families, 0..) |name, i| {
        errdefer std.debug.print("{s}\n", .{name});
        if (i > 0) try std.testing.expect(std.ascii.lessThanIgnoreCase(families[i - 1], name));
        var faces = catalog.facesOf(name);
        try std.testing.expect(faces.next() != null);
    }
    var none = catalog.facesOf("No Such Family");
    try std.testing.expectEqual(null, none.next());
}

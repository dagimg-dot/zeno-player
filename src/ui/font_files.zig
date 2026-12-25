const std = @import("std");
const system = @import("zeno-system");

/// Tells nanoui's `db` of a font's file, to be found by the name `family`.
/// Returns the number it knows the font by.
pub fn add(db: anytype, family: []const u8, font: system.fonts.Font) error{OutOfMemory}!u32 {
    const Face = std.meta.Elem(@TypeOf(db.faces.items));
    var style: @FieldType(Face, "style") = .{ .weight = font.weight };
    @memcpy(style.family[0..family.len], family);
    style.family_len = @intCast(family.len);
    const path = try db.gpa.dupe(u8, font.path);
    errdefer db.gpa.free(path);
    try db.faces.append(db.gpa, .{ .path = path, .index = font.index, .style = style });
    return @intCast(db.faces.items.len - 1);
}

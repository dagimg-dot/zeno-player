pub const controls = @import("controls.zig");
pub const drop_zone = @import("drop_zone.zig");
pub const fields = @import("fields.zig");
pub const fonts = @import("fonts.zig");
pub const icon = @import("icon.zig");
pub const logo = @import("logo.zig");
pub const motion = @import("motion.zig");
pub const round = scale.round;
pub const search_field = @import("search_field.zig");
pub const slider = @import("slider.zig");
pub const text_size = scale.text;
pub const theme = @import("theme.zig");
pub const tooltip = @import("tooltip.zig");

const scale = @import("scale.zig");

/// What launchers and desktops know of Zeno.
pub const desktop_entry = @embedFile("assets/app/zeno-player.desktop");

pub const Colors = theme.Colors;
pub const InstalledFonts = @import("InstalledFonts.zig");
pub const ScriptFonts = @import("ScriptFonts.zig");

test {
    @import("std").testing.refAllDecls(@This());
}

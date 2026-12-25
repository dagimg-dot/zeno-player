pub const About = @import("About.zig");
pub const Command = @import("command.zig").Command;
pub const SettingsWindow = @import("SettingsWindow.zig");
pub const State = @import("State.zig");
pub const Timer = @import("Timer.zig");
pub const Section = @import("setting.zig").Section;
pub const Setting = @import("setting.zig").Setting;
pub const desktop = @import("desktop.zig");
pub const settings_search = @import("settings_search.zig");
pub const touchpad = @import("touchpad.zig");

test {
    @import("std").testing.refAllDecls(@This());
    _ = @import("Message.zig");
    _ = @import("Notices.zig");
}

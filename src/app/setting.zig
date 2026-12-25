const std = @import("std");
const Timer = @import("Timer.zig");
const State = @import("State.zig");

/// A page of the settings window.
pub const Section = enum {
    subtitles,
    picture,
    timer,
    appearance,
    shortcuts,
    about,

    pub fn label(section: Section) []const u8 {
        return switch (section) {
            .subtitles => "Subtitles",
            .picture => "Picture",
            .timer => "Timer",
            .appearance => "Appearance",
            .shortcuts => "Shortcuts",
            .about => "About",
        };
    }

    /// Others it may be looked for by.
    pub fn words(section: Section) []const u8 {
        return switch (section) {
            .subtitles => "captions text",
            .picture => "video image",
            .timer => "sleep stop later",
            .appearance => "themes look colours colors font",
            .shortcuts => "keys keyboard hotkeys touchpad trackpad swipe fingers",
            .about => "version bug report help documentation github",
        };
    }
};

/// What can be set in the settings window: its name and where it is, once for
/// the pages and the search.
pub const Setting = enum {
    size,
    font,
    color,
    edge,
    bold,
    restyle,
    position,
    delay,
    shape,
    turn,
    fill,
    zoom,
    brightness,
    contrast,
    saturation,
    when,
    time,
    then,
    command,
    mode,
    interface_font,

    pub fn section(setting: Setting) Section {
        return switch (setting) {
            .size, .font, .color, .edge, .bold, .restyle, .position, .delay => .subtitles,
            .shape, .turn, .fill, .zoom, .brightness, .contrast, .saturation => .picture,
            .when, .time, .then, .command => .timer,
            .mode, .interface_font => .appearance,
        };
    }

    pub fn label(setting: Setting) []const u8 {
        return switch (setting) {
            .size => "Size",
            .font => "Font",
            .color => "Colour",
            .edge => "Edge",
            .bold => "Bold",
            .restyle => "Restyle ASS subtitles",
            .position => "Position",
            .delay => "Delay",
            .shape => "Shape",
            .turn => "Turn",
            .fill => "Fill the window",
            .zoom => "Zoom",
            .brightness => "Brightness",
            .contrast => "Contrast",
            .saturation => "Saturation",
            .when => "When",
            .time => "Time",
            .then => "Then",
            .command => "Command",
            .mode => "Mode",
            .interface_font => "Interface font",
        };
    }

    /// Others it may be looked for by.
    pub fn words(setting: Setting) []const u8 {
        return switch (setting) {
            .size => "bigger smaller scale",
            .font => "typeface sans serif mono",
            .color => "color",
            .edge => "outline shadow box border background",
            .bold => "weight thick",
            .restyle => "ssa style override",
            .position => "higher lower place height",
            .delay => "sync timing sooner later",
            .shape => "aspect ratio 16:9 4:3",
            .turn => "rotate rotation",
            .fill => "crop black bars",
            .zoom => "bigger scale",
            .brightness => "lighter darker",
            .contrast => "",
            .saturation => "colour color grey",
            .when => "file playlist ends",
            .time => "minutes hours",
            .then => "pause quit close sleep shut down command",
            .command => "sleep shut down script",
            .mode => "dark light system appearance",
            .interface_font => "typeface text letters family",
        };
    }

    /// Whether its page has it now: some come and go with others.
    pub fn shown(setting: Setting, s: *const State) bool {
        const plan = s.timer.plan();
        return switch (setting) {
            .when, .then => s.timer.running == null,
            .time => s.timer.running == null and plan.when == .time,
            .command => s.timer.running == null and Timer.moveOf(plan.action) != null,
            else => true,
        };
    }
};

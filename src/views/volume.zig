const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;
const command_button = @import("command_button.zig");

const ui = nanoui.ui;

pub const slider_width = 84;

pub fn draw(c: *ui.Context, s: *State, k: zeno_ui.Colors, with_slider: bool) void {
    const p = s.player;
    const silent = p.muted or p.volume == 0;
    command_button.draw(c, s, k, .mute, .{ .icon = if (silent) .muted else if (p.volume < 50) .volume_low else .volume });
    if (!with_slider) return;

    ui.key(c, "volume");
    const bar = zeno_ui.slider.draw(c, k, .{ .px = slider_width }, 24, if (p.muted) 0 else @floatCast(p.volume / 100), .{}, .{
        .role = .slider,
        .label = "Volume",
        .value = c.print("{d:.0}%", .{p.volume}),
    });
    if (bar.interaction.hovered) s.overlay.under = .volume;
    if (bar.interaction.pressed) if (bar.pointer) |at| {
        const percent = @round(at * 100);
        if (percent != p.volume or p.muted) s.playback.setVolume(percent);
    };
}

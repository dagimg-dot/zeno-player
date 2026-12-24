const app = @import("zeno-app");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");

const controls = zeno_ui.controls;

pub const Look = struct {
    icon: zeno_ui.icon.Name,
    active: bool = false,
    size: f32 = 34,
    icon_size: f32 = 19,
};

pub fn draw(c: *nanoui.ui.Context, s: *app.State, k: zeno_ui.Colors, command: app.Command, look: Look) void {
    const pressed = controls.iconButton(c, k, .{
        .icon = look.icon,
        .label = command.label(s),
        .key = command.key(),
        .active = look.active,
        .disabled = !command.available(s),
        .size = look.size,
        .icon_size = look.icon_size,
    });
    if (pressed) command.run(s);
}

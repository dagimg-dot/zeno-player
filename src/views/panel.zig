const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const State = @import("zeno-app").State;

const ui = nanoui.ui;

/// Room for a panel's own buttons between this and `endHeader`.
pub fn beginHeader(c: *ui.Context, k: zeno_ui.Colors, title: []const u8) ui.Div {
    const row = ui.div(c).row().wFull().h(56).pl(18).pr(10).gap(2).itemsCenter();
    ui.text(c, title, .{ .size = 16, .weight = .semibold, .color = k.text });
    ui.spacer(c);
    return row;
}

pub fn endHeader(c: *ui.Context, s: *State, k: zeno_ui.Colors, row: ui.Div) void {
    if (button(c, k, .{ .icon = .close, .label = "Close" })) s.overlay.panel = null;
    row.end();
}

pub fn header(c: *ui.Context, s: *State, k: zeno_ui.Colors, title: []const u8) void {
    endHeader(c, s, k, beginHeader(c, k, title));
}

pub fn button(c: *ui.Context, k: zeno_ui.Colors, look: struct { icon: zeno_ui.icon.Name, label: []const u8, disabled: bool = false }) bool {
    return zeno_ui.controls.iconButton(c, k, .{ .icon = look.icon, .label = look.label, .disabled = look.disabled, .size = 32, .icon_size = 18 });
}

pub fn beginFields(c: *ui.Context) ui.Div {
    return ui.div(c).column().wFull().grow().h(0).px(18).pb(18).gap(20).scrollY();
}

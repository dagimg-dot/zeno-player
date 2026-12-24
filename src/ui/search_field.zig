const nanoui = @import("nanoui");
const controls = @import("controls.zig");
const icon = @import("icon.zig");
const scale = @import("scale.zig");
const theme = @import("theme.zig");

const ui = nanoui.ui;

/// `key`, which moves the keyboard there, is said while it is empty.
pub fn draw(c: *ui.Context, k: theme.Colors, query: *ui.TextBuffer, key: []const u8) ui.TextFieldResult {
    ui.key(c, "search");
    const box = ui.div(c).row().wFull().h(34).pl(10).pr(6).gap(7).itemsCenter().rounded(scale.round.card).bg(k.panel);
    defer box.end();
    icon.draw(c, .search, 15, k.secondary);
    ui.key(c, "text");
    const field = ui.textField(c, query, .{ .width = .fill, .size = scale.text.body, .bare = true, .placeholder = "Search", .placeholder_color = k.secondary });
    _ = box.border(if (field.focused) k.accent.alpha(0.6) else k.separator);
    if (query.text().len > 0) {
        if (controls.iconButton(c, k, .{ .icon = .close, .label = "Clear", .size = 22, .icon_size = 13 })) query.clear();
    } else if (!field.focused) {
        const hint = ui.div(c).row().pr(4);
        defer hint.end();
        ui.text(c, key, .{ .size = scale.text.small, .color = k.secondary });
    }
    return field;
}

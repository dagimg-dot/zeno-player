const app = @import("zeno-app");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");

const Group = zeno_ui.fields.Group;
const Spot = zeno_ui.fields.Spot;

/// What a page of the settings is drawn with.
const Page = @This();

c: *nanoui.ui.Context,
s: *app.State,
k: zeno_ui.Colors,
/// What a search led to.
spot: *Spot,
/// How wide its cards are.
width: f32,

pub fn group(p: Page, title: []const u8) Group {
    return .begin(p.c, p.k, p.spot, title);
}

const std = @import("std");
const app = @import("zeno-app");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const Page = @import("Page.zig");
const about = @import("about.zig");
const appearance = @import("appearance.zig");
const frame = @import("../frame.zig");
const keys = @import("../keys.zig");
const picture = @import("picture.zig");
const shortcuts = @import("shortcuts.zig");
const sidebar = @import("sidebar.zig");
const sight = @import("../sight.zig");
const subtitles = @import("subtitles.zig");
const timer = @import("timer.zig");

const ui = nanoui.ui;
const Spot = zeno_ui.fields.Spot;
const State = app.State;

/// Wider, a name and its control would be far apart.
const widest = 640;
const least_margin = 20;

/// What a search led to, lit up for a moment.
const Found = struct {
    name: u64 = 0,
    since: f64 = 0,
    /// Drawn so often since.
    frames: u8 = 0,

    const lit = 1.6;
    const fading = 0.6;

    fn glow(f: Found, now: f64) f32 {
        if (f.name == 0) return 0;
        return @floatCast(std.math.clamp((f.since + lit - now) / fading, 0, 1));
    }
};

pub fn window(s: *State, c: *ui.Context) void {
    const w = &s.settings_window;
    const typing = keys.begin(c, &w.keyboard);
    // Last, so that a slider has the arrows before the player.
    defer keys.handle(c, s, typing, w.keyboard, escape);
    if (c.shortcut(.{ .key = ui.Shortcut.left, .alt = true })) w.back();
    if (c.shortcut(.{ .key = ui.Shortcut.right, .alt = true })) w.forward();
    s.script_fonts.begin(c);
    const k = frame.begin(c, s, w.keyboard);
    if (c.input.pressed and c.hot == 0 and c.scrollbar_drag == null) {
        // Many desktops draw no title bar to hold it by.
        s.screen.moveDialog();
        c.input.down = false;
    }

    defer s.script_fonts.prepare(c);
    const root = ui.div(c).sizeFull().row().bg(k.page);
    defer root.end();
    sidebar.draw(c, s, k);
    _ = c.leaf(.{ .width = .{ .px = 1 }, .height = .fill, .background = k.separator }, .none, null);

    const found = c.state(Found, "found");
    if (w.takeFound()) |name| found.* = .{ .name = Spot.hash(name), .since = c.time };
    var spot: Spot = .{ .name = found.name, .glow = found.glow(c.time) };
    if (spot.glow > 0) c.animationFrame() else found.name = 0;
    // Where it is shows in the second. Now: what the page keeps may move this.
    found.frames +|= 1;
    const bring = spot.name != 0 and found.frames == 2;

    const room = c.size.w - sidebar.width - 1;
    const margin = @max(least_margin, (room - widest) / 2);
    const page: Page = .{ .c = c, .s = s, .k = k, .spot = &spot, .width = room - 2 * margin };
    const side = ui.div(c).column().grow().w(0).hFull();
    defer side.end();
    header(page, margin);

    // Each section keeps its own place when scrolled.
    ui.key(c, @tagName(w.section()));
    const content = ui.div(c).column().wFull().h(0).grow().px(margin).pt(6).pb(24).gap(22).scrollY().scrollEdgeFade(16).scrollBarFades();
    defer content.end();
    switch (w.section()) {
        .subtitles => subtitles.draw(page),
        .picture => picture.draw(page),
        .timer => timer.draw(page),
        .appearance => appearance.draw(page),
        .shortcuts => shortcuts.draw(page),
        .about => about.draw(page),
    }
    sight.follow(c, content.id(), content.index + 1, 24);
    if (bring) if (spot.rect) |rect| sight.bring(c, content.id(), rect, 60);
}

fn header(p: Page, margin: f32) void {
    const w = &p.s.settings_window;
    const row = ui.div(p.c).row().wFull().h(56).px(margin).gap(13).itemsCenter();
    defer row.end();
    if (zeno_ui.controls.backForward(p.c, p.k, .init(.{ .back = w.visited.canGoBack(), .forward = w.visited.canGoForward() }))) |way| switch (way) {
        .back => w.back(),
        .forward => w.forward(),
    };
    ui.text(p.c, w.section().label(), .{ .size = zeno_ui.text_size.title, .weight = .semibold, .color = p.k.text });
    ui.spacer(p.c);
    switch (w.section()) {
        .subtitles => subtitles.drawHeader(p),
        .picture => picture.drawHeader(p),
        .timer, .appearance, .shortcuts, .about => {},
    }
}

fn escape(s: *State) void {
    s.settings_window.close();
}

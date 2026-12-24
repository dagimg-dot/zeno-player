const app = @import("zeno-app");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const Page = @import("Page.zig");

const ui = nanoui.ui;

const logo_side = 72;

const links = [_]struct { app.About.Link, zeno_ui.icon.Name, []const u8 }{
    .{ .github, .github, "GitHub" },
    .{ .documentation, .documentation, "Documentation" },
    .{ .report, .bug, "Report a bug" },
};

pub fn draw(p: Page) void {
    const c = p.c;
    const about = &p.s.about;
    const whole = ui.div(c).column().wFull().itemsCenter().pt(24).gap(26);
    defer whole.end();
    zeno_ui.logo.atRest(c, logo_side);
    {
        const words = ui.div(c).column().wFull().itemsCenter().gap(8);
        defer words.end();
        ui.text(c, "Zeno Player", .{ .size = zeno_ui.text_size.title, .weight = .bold, .color = p.k.text });
        ui.text(c, "A fast video player for Linux, in the spirit of PotPlayer", .{ .size = zeno_ui.text_size.body, .color = p.k.text });
        const build = ui.div(c).column().itemsCenter().gap(2).pt(2);
        defer build.end();
        const commit = if (about.commit.len > 0) c.print(" - Commit {s}", .{about.commit}) else "";
        for ([_][]const u8{
            c.print("Version {s}{s}", .{ about.version, commit }),
            c.print("({s} - {s})", .{ app.About.built_with, about.mpv.slice() }),
        }) |line| ui.text(c, line, .{ .size = zeno_ui.text_size.small, .color = p.k.secondary });
    }
    const buttons = ui.div(c).column().w(200).gap(12);
    defer buttons.end();
    for (links) |it| {
        const link, const icon, const label = it;
        if (zeno_ui.controls.linkButton(c, p.k, icon, label)) about.open(link);
    }
}

const std = @import("std");
const app = @import("zeno-app");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");
const Page = @import("Page.zig");

const ui = nanoui.ui;
const controls = zeno_ui.controls;
const Timer = core.Timer;
const name = app.Setting.label;

pub fn draw(p: Page) void {
    if (p.s.timer.running) |running| progress(p, running) else plan(p);
}

fn plan(p: Page) void {
    const t = &p.s.timer;
    var wanted = t.plan();
    {
        var g = p.group("");
        defer g.end();
        g.pick(name(.when), Timer.When, &wanted.when, &.{ "After a while", "This file ends", "The playlist ends" });
        if (wanted.when == .time) g.range(name(.time), &wanted.minutes, Timer.least_minutes, Timer.most_minutes, " min");
        g.pick(name(.then), Timer.Action, &wanted.action, &.{ "Pause", "Close Zeno", "Sleep", "Shut down" });
        if (!std.meta.eql(wanted, t.plan())) t.setPlan(wanted);
        if (app.Timer.moveOf(wanted.action)) |move| {
            const command = t.typed.getPtr(move);
            // Not before its letters are known.
            if (p.s.script_fonts.covers(p.c, command.text()) and g.entry(name(.command), command, "Leave empty to ask the system")) t.commandTyped(move);
        }
    }
    obstacle(p);

    const row = ui.div(p.c).row().wFull();
    defer row.end();
    if (controls.button(p.c, p.k, "Start timer")) t.start();
}

fn progress(p: Page, running: Timer) void {
    const t = &p.s.timer;
    ui.text(p.c, p.c.print("{f}", .{running}), .{ .size = zeno_ui.text_size.title, .weight = .medium, .tabular = true, .color = p.k.text });
    obstacle(p);

    const row = ui.div(p.c).row().wFull().gap(8);
    defer row.end();
    if (running.due != null and controls.button(p.c, p.k, "10 more minutes")) t.extend();
    if (controls.button(p.c, p.k, "Stop timer")) t.stop();
}

/// Said while there is still time to do something about it.
fn obstacle(p: Page) void {
    var buf: [160]u8 = undefined;
    const why = p.s.timer.obstacle(&buf) orelse return;
    p.c.frameIn(app.Timer.fresh);
    ui.text(p.c, p.c.print("The computer can't do that now. {s}", .{why}), .{ .size = zeno_ui.text_size.body, .color = p.k.secondary, .wrap = true });
}

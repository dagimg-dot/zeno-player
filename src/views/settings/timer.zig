const std = @import("std");
const app = @import("zeno-app");
const core = @import("zeno-core");
const nanoui = @import("nanoui");
const zeno_ui = @import("zeno-ui");

const ui = nanoui.ui;
const controls = zeno_ui.controls;
const fields = zeno_ui.fields;
const Timer = core.Timer;

pub fn draw(c: *ui.Context, s: *app.State, k: zeno_ui.Colors) void {
    if (s.timer.running) |running| progress(c, s, k, running) else plan(c, s, k);
}

fn plan(c: *ui.Context, s: *app.State, k: zeno_ui.Colors) void {
    const t = &s.timer;
    var p = t.plan();
    fields.choice(c, k, "When", Timer.When, &p.when, &.{ "After a while", "This file ends", "The playlist ends" });
    if (p.when == .time) fields.range(c, k, "Time", &p.minutes, Timer.least_minutes, Timer.most_minutes, " min");
    fields.choice(c, k, "Then", Timer.Action, &p.action, &.{ "Pause", "Close Zeno", "Sleep", "Shut down" });
    if (!std.meta.eql(p, t.plan())) t.setPlan(p);
    if (app.Timer.moveOf(p.action)) |move| {
        ui.key(c, @tagName(move));
        const box = ui.div(c).column().wFull();
        defer box.end();
        if (fields.line(c, k, "Command", t.typed.getPtr(move), "Leave empty to ask the system")) t.commandTyped(move);
    }
    obstacle(c, s, k);

    const row = ui.div(c).row().wFull();
    defer row.end();
    if (controls.button(c, k, "Start timer")) t.start();
}

fn progress(c: *ui.Context, s: *app.State, k: zeno_ui.Colors, running: Timer) void {
    ui.text(c, c.print("{f}", .{running}), .{ .size = 17, .weight = .medium, .tabular = true, .color = k.text });
    obstacle(c, s, k);

    const row = ui.div(c).row().wFull().gap(8);
    defer row.end();
    if (running.due != null and controls.button(c, k, "10 more minutes")) s.timer.extend();
    if (controls.button(c, k, "Stop timer")) s.timer.stop();
}

/// Said while there is still time to do something about it.
fn obstacle(c: *ui.Context, s: *app.State, k: zeno_ui.Colors) void {
    var buf: [160]u8 = undefined;
    const why = s.timer.obstacle(&buf) orelse return;
    c.frameIn(app.Timer.fresh);
    ui.text(c, c.print("The computer can't do that now. {s}", .{why}), .{ .size = 13, .color = k.secondary, .wrap = true });
}

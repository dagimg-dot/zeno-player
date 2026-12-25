const std = @import("std");

const Module = std.Build.Module;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const about = b.addOptions();
    about.addOption([]const u8, "version", @import("build.zig.zon").version);
    about.addOption([]const u8, "commit", commit(b));
    const layers: Layers = .init(b, target, optimize, about.createModule());

    const exe = b.addExecutable(.{ .name = "zeno-player", .root_module = layers.main });
    b.installArtifact(exe);
    if (target.result.os.tag == .linux) {
        b.installFile("src/ui/assets/app/zeno-player.desktop", "share/applications/zeno-player.desktop");
        b.installFile("src/ui/assets/app/zeno-player.svg", "share/icons/hicolor/scalable/apps/zeno-player.svg");
        for ([_][]const u8{ "16x16", "22x22" }) |size| {
            b.installFile("src/ui/assets/app/zeno-player-small.svg", b.fmt("share/icons/hicolor/{s}/apps/zeno-player.svg", .{size}));
        }
    }

    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Play files (zig build run -- FILE...)").dependOn(&run.step);

    const filters = b.option([]const []const u8, "test-filter", "Run only the tests with this in their name") orelse &.{};
    const tests = b.step("test", "Run every test");
    for (layers.all()) |layer| {
        const run_tests = b.addRunArtifact(b.addTest(.{ .name = layer.name, .root_module = layer.module, .filters = filters }));
        run_tests.setCwd(b.path("."));
        // Never the desktop they run on: a key pressed in one opens its file picker.
        run_tests.setEnvironmentVariable("DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent");
        b.step(b.fmt("test-{s}", .{layer.name}), b.fmt("Test {s}", .{layer.what})).dependOn(&run_tests.step);
        tests.dependOn(&run_tests.step);
    }

    const cross = b.step("check-cross", "Check that every layer compiles for Windows and macOS");
    for ([_]std.Target.Query{
        .{ .cpu_arch = .x86_64, .os_tag = .windows },
        .{ .cpu_arch = .aarch64, .os_tag = .macos },
    }) |query| {
        const other: Layers = .init(b, b.resolveTargetQuery(query), .Debug, about.createModule());
        // Those systems' libraries aren't here, and analysing the code needs none.
        for (other.main.getGraph().modules) |module| {
            module.link_objects.clearRetainingCapacity();
            module.frameworks.clearRetainingCapacity();
        }
        cross.dependOn(&b.addObject(.{ .name = "zeno-player", .root_module = other.main }).step);
    }

    const fmt = b.addFmt(.{
        .paths = &.{ b.path("build.zig"), b.path("build.zig.zon"), b.path("core"), b.path("system"), b.path("src") },
        .check = true,
    });
    const check = b.step("check", "Check the formatting and that everything builds");
    check.dependOn(&fmt.step);
    check.dependOn(&exe.step);
    check.dependOn(cross);
}

/// The one this is built from, with a + when files have changed since, or ""
/// when git can't tell, as in an archive of the code.
fn commit(b: *std.Build) []const u8 {
    // What git says depends on every file, so it is asked each time.
    b.graph.poisonCache();
    const root = b.root.toString(b.allocator) catch @panic("OOM");
    // Only this folder's own: it may lie in another repository.
    const said = b.runFallible(&.{ "git", "--git-dir=.git", "describe", "--always", "--dirty=+", "--exclude=*" }, .{ .stderr_behavior = .ignore, .cwd = .{ .path = root } });
    return if (said == .success) std.mem.trim(u8, said.success, "\n") else "";
}

/// Each layer sees only those it is given here, so nothing can import upwards.
const Layers = struct {
    core: *Module,
    system: *Module,
    mpv: *Module,
    player: *Module,
    screen: *Module,
    ui: *Module,
    app: *Module,
    views: *Module,
    main: *Module,
    behaviour: *Module,

    fn init(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, about: *Module) Layers {
        const maker: Maker = .{ .b = b, .target = target, .optimize = optimize };
        const linux = target.result.os.tag == .linux;
        const nanoui = b.dependency("nanoui", .{ .target = target, .optimize = optimize, .wayland = true }).module("nanoui");

        const core = maker.module("core/root.zig");

        const system = maker.module("system/root.zig");
        system.addImport("zeno-core", core);
        if (linux) system.addImport("fontconfig", maker.headers("system/fonts/linux/fontconfig.h", &.{"fontconfig"}));

        const mpv = maker.module("src/mpv/root.zig");
        mpv.addImport("zeno-core", core);
        mpv.linkSystemLibrary("mpv", .{});

        const player = maker.module("src/player/root.zig");
        player.addImport("zeno-core", core);
        player.addImport("zeno-system", system);
        player.addImport("zeno-mpv", mpv);

        const screen = maker.module("src/screen/root.zig");
        screen.addImport("nanoui", nanoui);
        screen.addImport("zeno-core", core);
        screen.addImport("zeno-system", system);
        screen.addImport("zeno-mpv", mpv);
        if (linux) screen.addImport("gpu", maker.headers("src/screen/linux/gpu.h", &.{ "gbm", "EGL" }));

        const ui = maker.module("src/ui/root.zig");
        ui.addImport("nanoui", nanoui);
        ui.addImport("zeno-core", core);
        ui.addImport("zeno-system", system);

        const app = maker.module("src/app/root.zig");
        app.addImport("nanoui", nanoui);
        app.addImport("zeno-core", core);
        app.addImport("zeno-system", system);
        app.addImport("zeno-player", player);
        app.addImport("zeno-screen", screen);
        app.addImport("zeno-ui", ui);

        const views = maker.module("src/views/root.zig");
        views.addImport("nanoui", nanoui);
        views.addImport("zeno-core", core);
        views.addImport("zeno-screen", screen);
        views.addImport("zeno-ui", ui);
        views.addImport("zeno-app", app);

        const main = maker.module("src/main.zig");
        const behaviour = maker.module("src/tests/root.zig");
        for ([_]*Module{ main, behaviour }) |top| {
            top.addImport("nanoui", nanoui);
            top.addImport("zeno-core", core);
            top.addImport("zeno-system", system);
            top.addImport("zeno-player", player);
            top.addImport("zeno-screen", screen);
            top.addImport("zeno-ui", ui);
            top.addImport("zeno-app", app);
            top.addImport("zeno-views", views);
        }
        behaviour.addImport("zeno-mpv", mpv);
        main.addImport("about", about);

        return .{
            .core = core,
            .system = system,
            .mpv = mpv,
            .player = player,
            .screen = screen,
            .ui = ui,
            .app = app,
            .views = views,
            .main = main,
            .behaviour = behaviour,
        };
    }

    const Layer = struct { name: []const u8, what: []const u8, module: *Module };

    fn all(l: Layers) [10]Layer {
        return .{
            .{ .name = "core", .what = "the plain data and its rules", .module = l.core },
            .{ .name = "system", .what = "files, folders and settings", .module = l.system },
            .{ .name = "mpv", .what = "the mpv client", .module = l.mpv },
            .{ .name = "player", .what = "the player", .module = l.player },
            .{ .name = "screen", .what = "the video output", .module = l.screen },
            .{ .name = "ui", .what = "the controls and themes", .module = l.ui },
            .{ .name = "app", .what = "the app's state", .module = l.app },
            .{ .name = "views", .what = "the views' layout", .module = l.views },
            .{ .name = "main", .what = "the command line", .module = l.main },
            .{ .name = "behaviour", .what = "the whole app, drawn offscreen", .module = l.behaviour },
        };
    }
};

const Maker = struct {
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,

    fn module(m: Maker, root: []const u8) *Module {
        return m.b.createModule(.{
            .root_source_file = m.b.path(root),
            .target = m.target,
            .optimize = m.optimize,
            .link_libc = true,
        });
    }

    fn headers(m: Maker, file: []const u8, libraries: []const []const u8) *Module {
        const c = m.b.addTranslateC(.{
            .root_source_file = m.b.path(file),
            .target = m.target,
            .optimize = m.optimize,
            .link_libc = true,
        }).createModule();
        for (libraries) |library| c.linkSystemLibrary(library, .{});
        return c;
    }
};

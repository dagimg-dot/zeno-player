const std = @import("std");
const about = @import("about");
const nanoui = @import("nanoui");
const system = @import("zeno-system");
const zeno_ui = @import("zeno-ui");
const Args = @import("Args.zig");
const Bench = @import("Bench.zig");
const Player = @import("zeno-player").Player;
const screen_layer = @import("zeno-screen");
const State = @import("zeno-app").State;
const views = @import("zeno-views");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(arena);
    const args = Args.parse(arena, argv[@min(1, argv.len)..]) catch {
        std.debug.print("{s}", .{Args.usage});
        std.process.exit(2);
    };
    if (args.version) return std.Io.File.stdout().writeStreamingAll(init.io, "zeno-player " ++ about.version ++ "\n");

    const app = try nanoui.App.create(init, .{ .name = "zeno-player" });
    defer app.destroy();
    if (!zeno_ui.fonts.register()) std.log.warn("the interface font couldn't be read", .{});

    var player: Player = try .init(init.gpa, .{ .hwdec = args.hwdec });
    defer player.deinit();
    var screen: screen_layer.Screen = .{};
    defer screen.detach();
    var state: State = undefined;
    state.init(init.gpa, init.io, &player, &screen, try system.folders.standard(init.io, arena));
    defer state.deinit();
    state.findFonts();
    state.activity.pinned = args.pin_controls;
    state.about.version = about.version;
    state.about.commit = about.commit;
    state.about.browse = nanoui.shell.openUrl;
    state.settings_window.view = .init(&state, views.settings_window);

    const window = screen_layer.newWindow(app, .{
        .title = "Zeno Player",
        .width = 1280,
        .height = 720,
        .min_width = 320,
        .min_height = 180,
        .content = .{ .view = .init(&state, views.window) },
    }, state.look.firstTheme()) catch |e| switch (@as(anyerror, e)) {
        error.NoDisplay, error.ConnectFailed => {
            std.debug.print("Zeno needs a Wayland desktop, and there is none to open its window on.\n", .{});
            std.process.exit(1);
        },
        else => return e,
    };
    try screen.attach(init.io, window, player.client);
    state.listen();

    if (args.paths.len > 0) {
        const paths = try arena.alloc([]const u8, args.paths.len);
        for (args.paths, paths) |path, *whole| whole.* = try system.media_files.absolute(init.io, arena, path);
        state.queue.open(paths, .replace);
    } else state.queue.restore();
    if (args.full_screen) screen.setFullScreen(true);

    var bench: Bench = .{ .app = app, .io = init.io, .state = &state };
    if (args.bench) |seconds| bench.start(seconds);
    try app.run();
    state.close();
    // The thread that still waits for the disk uses what would be freed now.
    if (state.memory.isSaving()) std.c._exit(0);
}

test {
    _ = Args;
}

const std = @import("std");
const core = @import("zeno-core");
const system = @import("zeno-system");
const State = @import("State.zig");
const Command = @import("command.zig").Command;

const Facts = system.Remote.Facts;

/// Those the desktop entry lists, so that both say the same.
pub const media_types = types: {
    @setEvalBranchQuota(20_000);
    const entry = @import("zeno-ui").desktop_entry;
    const key = "\nMimeType=";
    const from = std.mem.indexOf(u8, entry, key).? + key.len;
    break :types entry[from..std.mem.indexOfScalarPos(u8, entry, from, '\n').?];
};

/// Tells the desktop what is playing. To be called whenever it may have
/// changed.
pub fn tell(s: *State) void {
    if (s.remote) |remote| remote.tell(facts(s));
}

pub fn facts(s: *const State) Facts {
    const p = s.player;
    var f: Facts = .{
        .file = s.queue.files_opened,
        .speed = p.speed.rate(),
        .volume = if (p.muted) 0 else p.volume / 100,
        .can_play = s.queue.canPlay(),
        .full_screen = s.screen.isFullScreen(),
        .locked = s.overlay.locked,
    };
    const path = s.playback.file orelse return f;
    if (!p.open) return f;
    f.state = if (p.paused) .paused else .playing;
    f.waits = p.lost != null;
    f.path = .init(path);
    f.time = p.time;
    f.duration = p.duration;
    f.has_next = Command.available(.next, s);
    f.has_previous = Command.available(.previous, s);

    // What videos say of themselves is as often an advert.
    const tags = if (core.media.kindOf(path) == .audio) p.tags else @TypeOf(p.tags){};
    f.title = .init(if (tags.title.len > 0) tags.title else s.memory.names.of(path));
    f.artist = .init(tags.artist);
    f.album = .init(tags.album);
    return f;
}

/// Does what media keys, headphones or the desktop's panel asked for.
pub fn obey(s: *State) void {
    const remote = s.remote orelse return;
    while (remote.next()) |request| {
        do(s, request);
        // Its window is gone.
        if (request == .quit and !s.overlay.locked) return;
    }
    tell(s);
}

pub fn do(s: *State, request: system.Remote.Request) void {
    if (Command.held(s)) return;
    switch (request) {
        .play => s.queue.setPaused(false),
        .pause => s.queue.setPaused(true),
        .toggle => Command.run(.play, s),
        .stop => s.playback.stop(),
        .next => s.queue.skip(s.queue.playlist.next()),
        .previous => s.queue.skip(s.queue.playlist.previous()),
        .go_to => |seconds| s.playback.goTo(seconds),
        .set_speed => |times| s.playback.setSpeed(.nearest(times)),
        .set_volume => |volume| s.playback.setVolume(volume * 100),
        .set_full_screen => |full| s.screen.setFullScreen(full),
        .open => |path| s.queue.open(&.{path.slice()}, .replace),
        .quit => s.screen.close(),
    }
}

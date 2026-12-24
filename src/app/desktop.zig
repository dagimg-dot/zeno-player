const State = @import("State.zig");
const Command = @import("command.zig").Command;
const system = @import("zeno-system");

/// Tells the desktop what is playing. To be called whenever it may have
/// changed.
pub fn tell(s: *State) void {
    const remote = s.remote orelse return;
    const p = s.player;
    remote.tell(.{
        .state = if (!p.open) .stopped else if (p.paused) .paused else .playing,
        .file = s.queue.files_opened,
        .title = .init(s.queue.title()),
        .time = p.time,
        .duration = p.duration,
        .speed = @as(f64, @floatFromInt(p.speed.tenths)) / 10,
        .volume = p.volume / 100,
        .can_play = s.queue.canPlay(),
        .has_next = Command.available(.next, s),
        .has_previous = Command.available(.previous, s),
    });
}

/// Does what media keys, headphones or the desktop's panel asked for.
pub fn obey(s: *State) void {
    const remote = s.remote orelse return;
    while (remote.next()) |request| do(s, request);
}

pub fn do(s: *State, request: system.Remote.Request) void {
    if (Command.held(s)) return;
    switch (request) {
        .play => s.queue.setPaused(false),
        .pause => s.queue.setPaused(true),
        .toggle => Command.run(.play, s),
        .stop => s.playback.stop(),
        .next => Command.run(.next, s),
        .previous => Command.run(.previous, s),
        .go_to => |seconds| s.playback.goTo(seconds),
    }
}

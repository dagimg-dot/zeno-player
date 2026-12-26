const std = @import("std");

/// The sound of a film going on alone, while nobody sees the picture.
const Alone = @This();

/// When it may. To have the picture back mpv has to make all since the last
/// keyframe, often ten seconds of film, in the time a person waits for it.
pub const Terms = struct {
    /// Seconds nobody must have seen it before. A shorter look elsewhere would
    /// cost more work than it saves.
    patience: f64 = 10,
    /// Seconds a person sees the picture stand still. Once a file took longer to
    /// have it back, nobody must have seen it for `patience_then`.
    noticed: f64 = 0.5,
    patience_then: f64 = 60,
    /// How much of the computer the film may take: at an eighth, ten seconds
    /// of it are made in little over one.
    most_load: f64 = 1.0 / 8.0,
    /// Seconds. After them the sound waits for the picture, and that file keeps
    /// it from then on.
    longest_return: f64 = 2,
};

terms: Terms = .{},
/// Since when it has played on with nobody looking.
began: ?Moment = null,
/// When that was last looked at.
looked_at: f64 = 0,
/// This file's picture was missed once.
missed: bool = false,
/// The picture was asked for again, and isn't there yet.
back: ?struct {
    since: f64,
    /// Told mpv not to wait for the next one.
    looked: bool = false,
} = null,
/// It is to be saved once it is there.
picture_wanted: bool = false,

pub fn patience(a: *const Alone) f64 {
    return if (a.missed) a.terms.patience_then else a.terms.patience;
}

/// Since when it has played on, until `now`. mpv has news many times a second:
/// if there was none for long, the computer or Zeno was asleep and did no work,
/// and it counts from now on.
pub fn since(a: *Alone, now: Moment) Moment {
    const longest_silence = 2;
    if (now.time - a.looked_at > longest_silence) a.began = null;
    a.looked_at = now.time;
    const began = a.began orelse now;
    a.began = began;
    return began;
}

pub const Moment = struct {
    time: f64,
    /// Processor time Zeno had used by then.
    cpu: f64,

    /// How much of the computer it took since `before`, of 1.
    pub fn load(now: Moment, before: Moment) f64 {
        const cores: f64 = @floatFromInt(std.Thread.getCpuCount() catch 1);
        return (now.cpu - before.cpu) / (now.time - before.time) / cores;
    }
};

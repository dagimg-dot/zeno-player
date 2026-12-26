const std = @import("std");

/// The sound of a film going on alone, while nobody sees the picture.
const Alone = @This();

/// When it may. To have the picture back mpv has to make all since the last
/// keyframe, often ten seconds of film, in the time a person waits for it.
pub const Terms = struct {
    /// Seconds nobody must have seen it before. A shorter look elsewhere would
    /// cost more work than it saves.
    patience: f64 = 10,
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
/// The picture was asked for again, and isn't there yet.
back: ?struct {
    since: f64,
    /// Told mpv not to wait for the next one.
    looked: bool = false,
} = null,
/// It is to be saved once it is there.
picture_wanted: bool = false,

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

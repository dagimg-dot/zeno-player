const std = @import("std");
const c = @import("c.zig");
const core = @import("zeno-core");
const nodes = @import("node.zig");

const Track = core.Track;

/// mpv's own list, to be read before the next event is asked for. Null when
/// there is no file to have one.
pub const Tracks = struct {
    node: ?*const c.Node,

    pub fn read(list: Tracks, a: std.mem.Allocator) error{OutOfMemory}![]const Track {
        var out: std.ArrayList(Track) = .empty;
        for (nodes.items(list.node orelse return &.{})) |*item|
            if (try readTrack(a, item)) |t| try out.append(a, t);
        return out.items;
    }
};

pub const Chapters = struct {
    node: ?*const c.Node,

    pub fn read(list: Chapters, a: std.mem.Allocator) error{OutOfMemory}![]const core.Chapter {
        var out: std.ArrayList(core.Chapter) = .empty;
        for (nodes.items(list.node orelse return &.{})) |*item| {
            const map = nodes.Map.of(item) orelse continue;
            try out.append(a, .{ .time = map.double("time"), .title = try a.dupe(u8, map.text("title")) });
        }
        return out.items;
    }
};

fn readTrack(a: std.mem.Allocator, node: *const c.Node) error{OutOfMemory}!?Track {
    const map = nodes.Map.of(node) orelse return null;
    const kind_name = map.text("type");
    const kind: Track.Kind = if (std.mem.eql(u8, kind_name, "audio"))
        .audio
    else if (std.mem.eql(u8, kind_name, "sub"))
        .subtitle
    else
        return null;

    return .{
        .kind = kind,
        .id = map.int("id"),
        .title = try a.dupe(u8, map.text("title")),
        .lang = try a.dupe(u8, map.text("lang")),
        .channels = std.math.cast(u8, map.int("demux-channel-count")) orelse 0,
        .external = map.flag("external"),
        .file = try a.dupe(u8, map.text("external-filename")),
        .selected = map.flag("selected"),
        .default = map.flag("default"),
        .forced = map.flag("forced"),
        .hearing_impaired = map.flag("hearing-impaired"),
        .visual_impaired = map.flag("visual-impaired"),
    };
}

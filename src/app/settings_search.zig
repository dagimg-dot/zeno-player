const std = @import("std");
const core = @import("zeno-core");
const setting = @import("setting.zig");
const Command = @import("command.zig").Command;
const State = @import("State.zig");

const Fit = core.search.Fit;
const Section = setting.Section;
const Setting = setting.Setting;

/// A line of what was found: a page, or something on it.
pub const Hit = struct {
    section: Section,
    /// What the page calls it; null for the page itself.
    name: ?[]const u8,
    fit: ?Fit,

    fn better(_: void, a: Hit, b: Hit) bool {
        return a.fit.?.better(b.fit.?);
    }
};

/// Every page that `query` fits, or that has something it fits, each followed
/// by what is on it, the best first.
pub fn find(arena: std.mem.Allocator, s: *const State, query: []const u8) ![]const Hit {
    var pages: std.ArrayList([]const Hit) = .empty;
    for (std.enums.values(Section)) |section| {
        const page = try findOn(arena, s, section, query);
        if (bestOf(page) != null) try pages.append(arena, page);
    }
    std.mem.sort([]const Hit, pages.items, {}, struct {
        fn less(_: void, a: []const Hit, b: []const Hit) bool {
            return bestOf(a).?.better(bestOf(b).?);
        }
    }.less);
    return std.mem.concat(arena, Hit, pages.items);
}

/// The one to open when no other is picked.
pub fn best(hits: []const Hit) usize {
    const top = bestOf(hits) orelse return 0;
    for (hits, 0..) |hit, i| if (hit.fit == top) return i;
    unreachable;
}

fn bestOf(hits: []const Hit) ?Fit {
    var top: ?Fit = null;
    for (hits) |hit| if (hit.fit) |fit| {
        if (top == null or fit.better(top.?)) top = fit;
    };
    return top;
}

fn findOn(arena: std.mem.Allocator, s: *const State, section: Section, query: []const u8) ![]const Hit {
    var hits: std.ArrayList(Hit) = .empty;
    try hits.append(arena, .{ .section = section, .name = null, .fit = core.search.fit(query, section.label(), section.words()) });
    for (std.enums.values(Setting)) |x| {
        if (x.section() == section and x.shown(s)) try add(arena, &hits, query, x.label(), x.words());
    }
    switch (section) {
        .shortcuts => for (std.enums.values(Command)) |command| {
            if (command.key().len > 0) try add(arena, &hits, query, command.label(s), "");
        },
        .appearance => {
            const dark = s.look.isDark();
            for (s.look.themes.themes.items) |*theme| {
                if (theme.dark == dark) try add(arena, &hits, query, theme.name, theme.id);
            }
        },
        .subtitles, .picture, .timer, .about => {},
    }
    std.mem.sort(Hit, hits.items[1..], {}, Hit.better);
    return hits.items;
}

fn add(arena: std.mem.Allocator, hits: *std.ArrayList(Hit), query: []const u8, name: []const u8, words: []const u8) !void {
    const fit = core.search.fit(query, name, words) orelse return;
    try hits.append(arena, .{ .section = hits.items[0].section, .name = name, .fit = fit });
}

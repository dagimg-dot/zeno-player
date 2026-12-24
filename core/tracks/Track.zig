const Track = @This();

pub const Kind = enum { audio, subtitle };

kind: Kind,
/// mpv's number for it, counted for each kind from 1.
id: i64,
title: []const u8 = "",
lang: []const u8 = "",
channels: u8 = 0,
external: bool = false,
file: []const u8 = "",
selected: bool = false,
default: bool = false,
forced: bool = false,
hearing_impaired: bool = false,
visual_impaired: bool = false,

const Option = @import("../option.zig").Option;

/// mpv's own keys, menus and console, which no one can reach here. Each
/// would run in a thread of its own.
pub const without = [_][:0]const u8{
    "load-stats-overlay", "load-console",      "load-select",        "load-positioning",
    "load-commands",      "load-context-menu", "load-auto-profiles",
};

pub const playback = [_]Option{
    .{ "vo", "libmpv" },
    // The end holds the last picture, and "eof-reached" tells of it.
    .{ "keep-open", "yes" },
    .{ "volume-max", "100" },
};

/// One picture is wanted at a time: no reading ahead, few threads, each of
/// which holds pictures of its own, and cheap scaling.
pub const previews = [_]Option{
    .{ "vo", "libmpv" },
    .{ "hwdec", "no" },
    .{ "pause", "yes" },
    .{ "keep-open", "always" },
    .{ "aid", "no" },
    .{ "sid", "no" },
    .{ "sub-auto", "no" },
    .{ "audio-file-auto", "no" },
    .{ "hr-seek", "no" },
    .{ "cache", "no" },
    .{ "demuxer-readahead-secs", "0" },
    .{ "demuxer-max-bytes", "2MiB" },
    .{ "vd-lavc-threads", "2" },
    .{ "vd-lavc-fast", "yes" },
    .{ "vd-lavc-skiploopfilter", "all" },
    .{ "sws-scaler", "fast-bilinear" },
    .{ "sws-allow-zimg", "no" },
};

/// How far a link is read past what a picture takes. mpv's own 4 MiB would be
/// fetched for each, and most keyframes are far smaller. An mpv without curl
/// doesn't know the option.
pub const previews_ahead: Option = .{ "curl-buffer-size", "128KiB" };

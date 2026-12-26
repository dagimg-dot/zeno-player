//! The part of libmpv's client API that Zeno uses, declared here so that no
//! system needs mpv's headers to check the code.

pub const Handle = opaque {};
pub const RenderContext = opaque {};

/// Asked of the library when a client starts: the declarations hold for all of 2.x.
pub const api_major = 2;

pub const Format = enum(c_int) {
    none = 0,
    string = 1,
    flag = 3,
    int64 = 4,
    double = 5,
    node = 6,
    node_array = 7,
    node_map = 8,
    _,
};

pub const EventId = enum(c_int) {
    none = 0,
    log_message = 2,
    command_reply = 5,
    end_file = 7,
    file_loaded = 8,
    playback_restart = 21,
    property_change = 22,
    _,
};

pub const EndReason = enum(c_int) { eof = 0, stop = 2, quit = 3, @"error" = 4, redirect = 5, _ };

pub const Event = extern struct {
    id: EventId,
    @"error": c_int,
    reply: u64,
    data: ?*anyopaque,
};

pub const PropertyEvent = extern struct {
    name: [*:0]const u8,
    format: Format,
    data: ?*anyopaque,
};

pub const LogEvent = extern struct {
    prefix: [*:0]const u8,
    level: [*:0]const u8,
    text: [*:0]const u8,
    level_number: c_int,
};

pub const EndEvent = extern struct {
    reason: EndReason,
    @"error": c_int,
    entry: i64,
    insert: i64,
    insert_count: c_int,
};

pub const Node = extern struct {
    u: extern union {
        string: [*:0]const u8,
        flag: c_int,
        int64: i64,
        double: f64,
        list: *const NodeList,
    },
    format: Format,
};

pub const NodeList = extern struct {
    len: c_int,
    values: [*]const Node,
    keys: [*]const [*:0]const u8,
};

pub const RenderParam = extern struct {
    kind: enum(c_int) {
        end = 0,
        api_type = 1,
        opengl_init = 2,
        opengl_fbo = 3,
        advanced_control = 10,
        next_frame_info = 11,
        block_for_target_time = 12,
        skip_rendering = 13,
        drm_display = 16,
        software_size = 17,
        software_format = 18,
        software_stride = 19,
        software_pointer = 20,
    },
    data: ?*const anyopaque = null,
};

pub const GetProcAddress = *const fn (ctx: ?*anyopaque, name: [*:0]const u8) callconv(.c) ?*anyopaque;

pub const OpenGlInit = extern struct {
    get_proc_address: GetProcAddress,
    ctx: ?*anyopaque = null,
};

/// Of these Zeno knows only the node, which VAAPI decodes on.
pub const DrmDisplay = extern struct {
    fd: c_int = -1,
    crtc: c_int = -1,
    connector: c_int = -1,
    atomic_request: ?*anyopaque = null,
    render_node: c_int,
};

pub const Framebuffer = extern struct {
    fbo: c_int = 0,
    width: c_int = 0,
    height: c_int = 0,
    internal_format: c_int = 0,
};

pub const FrameInfo = extern struct {
    flags: packed struct(u64) { present: bool, redrawn: bool, repeated: bool, _: u61 },
    target_time: i64,
};

/// A picture is due, in what `mpv_render_context_update` answers.
pub const update_frame = 1;

pub const Wakeup = ?*const fn (ctx: ?*anyopaque) callconv(.c) void;

pub extern "c" fn mpv_client_api_version() c_ulong;
pub extern "c" fn mpv_error_string(code: c_int) [*:0]const u8;
pub extern "c" fn mpv_get_time_us(h: *Handle) i64;
pub extern "c" fn mpv_free(data: ?*anyopaque) void;
pub extern "c" fn mpv_create() ?*Handle;
pub extern "c" fn mpv_initialize(h: *Handle) c_int;
pub extern "c" fn mpv_terminate_destroy(h: *Handle) void;
pub extern "c" fn mpv_set_option_string(h: *Handle, name: [*:0]const u8, value: [*:0]const u8) c_int;
pub extern "c" fn mpv_command(h: *Handle, args: [*:null]const ?[*:0]const u8) c_int;
pub extern "c" fn mpv_command_async(h: *Handle, reply: u64, args: [*:null]const ?[*:0]const u8) c_int;
pub extern "c" fn mpv_get_property(h: *Handle, name: [*:0]const u8, format: Format, data: *anyopaque) c_int;
pub extern "c" fn mpv_get_property_string(h: *Handle, name: [*:0]const u8) ?[*:0]u8;
pub extern "c" fn mpv_observe_property(h: *Handle, reply: u64, name: [*:0]const u8, format: Format) c_int;
pub extern "c" fn mpv_free_node_contents(node: *Node) void;
pub extern "c" fn mpv_request_log_messages(h: *Handle, level: [*:0]const u8) c_int;
pub extern "c" fn mpv_wait_event(h: *Handle, timeout: f64) *const Event;
pub extern "c" fn mpv_set_wakeup_callback(h: *Handle, wakeup: Wakeup, ctx: ?*anyopaque) void;

pub extern "c" fn mpv_render_context_create(out: *?*RenderContext, h: *Handle, params: [*]const RenderParam) c_int;
pub extern "c" fn mpv_render_context_free(r: *RenderContext) void;
pub extern "c" fn mpv_render_context_set_update_callback(r: *RenderContext, wakeup: Wakeup, ctx: ?*anyopaque) void;
pub extern "c" fn mpv_render_context_update(r: *RenderContext) u64;
pub extern "c" fn mpv_render_context_get_info(r: *RenderContext, param: RenderParam) c_int;
pub extern "c" fn mpv_render_context_render(r: *RenderContext, params: [*]const RenderParam) c_int;

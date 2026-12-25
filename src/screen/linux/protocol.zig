//! The numbers Wayland gives its requests and events, for what Zeno says and
//! hears itself.

pub const wl_display = struct {
    pub const id = 1;
    pub const get_registry = 1;
};

pub const wl_registry = struct {
    pub const bind = 0;
    pub const event = struct {
        pub const global = 0;
    };
};

pub const wl_compositor = struct {
    pub const create_surface = 0;
    pub const create_region = 1;
};

pub const wl_region = struct {
    pub const destroy = 0;
};

pub const wl_surface = struct {
    pub const attach = 1;
    pub const frame = 3;
    pub const set_input_region = 5;
    pub const commit = 6;
    pub const damage_buffer = 9;
};

pub const xdg_toplevel = struct {
    pub const set_parent = 1;
};

pub const wl_subcompositor = struct {
    pub const get_subsurface = 1;
};

pub const wl_subsurface = struct {
    pub const set_position = 1;
    pub const place_below = 3;
    pub const set_sync = 4;
    pub const set_desync = 5;
};

pub const wp_viewporter = struct {
    pub const get_viewport = 1;
};

pub const wp_viewport = struct {
    pub const set_source = 1;
    pub const set_destination = 2;
};

pub const wl_buffer = struct {
    pub const destroy = 0;
    pub const event = struct {
        pub const release = 0;
    };
};

pub const wl_seat = struct {
    pub const get_pointer = 0;
};

pub const wl_pointer = struct {
    pub const set_cursor = 0;
    pub const event = struct {
        pub const enter = 0;
        pub const leave = 1;
        pub const motion = 2;
        pub const axis = 4;
        pub const frame = 5;
        pub const axis_source = 6;
        pub const axis_stop = 7;
        pub const axis_discrete = 8;
        pub const axis_value120 = 9;
        pub const axis_relative_direction = 10;
    };
    pub const vertical = 0;
    pub const horizontal = 1;
    pub const finger = 1;
    pub const continuous = 2;
    pub const inverted = 1;
};

pub const wl_data_device_manager = struct {
    pub const get_data_device = 1;
};

pub const wl_data_device = struct {
    pub const event = struct {
        pub const data_offer = 0;
        pub const enter = 1;
        pub const leave = 2;
        pub const motion = 3;
        pub const drop = 4;
        pub const selection = 5;
    };
};

pub const wl_data_offer = struct {
    pub const accept = 0;
    pub const receive = 1;
    pub const destroy = 2;
    pub const finish = 3;
    pub const set_actions = 4;
    pub const copy = 1;
    pub const event = struct {
        pub const offer = 0;
    };
};

pub const zwp_linux_dmabuf = struct {
    pub const create_params = 1;
    pub const get_default_feedback = 2;
    pub const event = struct {
        pub const modifier = 1;
    };
};

pub const zwp_linux_dmabuf_feedback = struct {
    pub const destroy = 0;
    pub const event = struct {
        pub const done = 0;
        pub const format_table = 1;
        pub const main_device = 2;
    };
};

pub const zwp_linux_buffer_params = struct {
    pub const destroy = 0;
    pub const add = 1;
    pub const create_immed = 3;
};

pub const wp_presentation = struct {
    pub const feedback = 1;
};

pub const wp_presentation_feedback = struct {
    pub const zero_copy = 0x8;
    pub const event = struct {
        pub const presented = 1;
        pub const discarded = 2;
    };
};

pub const zwp_idle_inhibit_manager = struct {
    pub const create_inhibitor = 1;
};

pub const zwp_idle_inhibitor = struct {
    pub const destroy = 0;
};

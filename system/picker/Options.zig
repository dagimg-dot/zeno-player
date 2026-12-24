/// The strings must outlive the picker.
const Options = @This();

pub const Filter = struct {
    name: [:0]const u8,
    /// Endings without the dot.
    extensions: []const []const u8,
};

pub const Mode = union(enum) {
    open,
    /// The name offered.
    save: [:0]const u8,
};

title: [:0]const u8,
filter: ?Filter = null,
mode: Mode = .open,

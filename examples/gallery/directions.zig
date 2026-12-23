//! The directions on the idea wheel. Several specimens and compositions show them.
const totemui = @import("totemui");

const Item = totemui.readouts.idea_wheel.Item;

/// Clockwise from twelve o'clock.
pub const items = [_]Item{
    .{ .id = "fork", .label = "FORK" },
    .{ .id = "hold", .label = "HOLD" },
    .{ .id = "expand", .label = "EXPAND" },
    .{ .id = "cut", .label = "CUT" },
    .{ .id = "reframe", .label = "REFRAME" },
    .{ .id = "cite", .label = "CITE" },
    .{ .id = "branch", .label = "BRANCH" },
    .{ .id = "synth", .label = "SYNTH", .pinned = true },
};

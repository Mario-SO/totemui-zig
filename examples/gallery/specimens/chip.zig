//! Chip: a label and its value.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct { treatment: totemui.readouts.value.Treatment = .inverse };

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Style", &state.treatment);
    totemui.chip(@src(), .{
        .label = "GAIN",
        .value = .{ .text = "0.72" },
        .treatment = state.treatment,
    }, .{ .tag = "specimen-chip" });
}

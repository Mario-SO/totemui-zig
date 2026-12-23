//! Value: the gain as a number.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    style: totemui.readouts.value.Treatment = .inverse,
    om: chrome.Parts(struct { prefix: bool = false, unit: bool = false }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Style", &state.style);
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    totemui.value(@src(), .{
        .value = .{ .number = shared.level.gain },
        .treatment = state.style,
        .om = .{
            .prefix = if (show.prefix) .{ .text = "GAIN" } else .off,
            .unit = if (show.unit) .{ .text = "%" } else .off,
        },
    }, .{});
}

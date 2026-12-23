//! Delta: how far the gain moved from its baseline.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    layout: totemui.readouts.delta.Layout = .@"inline",
    om: chrome.Parts(struct { current: bool = false }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Layout", &state.layout);
    chrome.optional(@src(), &state.om);
    totemui.delta(@src(), .{
        .baseline = shared.level.baseline,
        .current = shared.level.gain,
        .layout = state.layout,
        .om = .{ .current = if (state.om.show.current) .on else .off },
    }, .{});
}

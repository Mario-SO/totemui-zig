//! Counter: how much of the total is used, or how often the pad was hit.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    layout: totemui.readouts.counter.Layout = .@"inline",
    om: chrome.Parts(struct { remaining: bool = false }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Layout", &state.layout);
    chrome.optional(@src(), &state.om);
    const count = shared.count;
    totemui.counter(@src(), .{
        .current = if (count.hits > 0) count.hits else count.used,
        .total = 1000,
        .layout = state.layout,
        .om = .{ .remaining = if (state.om.show.remaining) .on else .off },
    }, .{ .tag = "specimen-counter" });
}

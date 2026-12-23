//! TimeAxis: the shared playhead on a span of a minute.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

/// 2026-12-19 13:04:32 UTC.
const stamp = 1_797_685_472_000;

pub const State = struct {
    ticks: totemui.readouts.time_axis.Ticks = .none,
    om: chrome.Parts(struct { clock: bool = false }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Ticks", &state.ticks);
    chrome.optional(@src(), &state.om);
    totemui.timeAxis(@src(), .{
        .elapsed = shared.timeline.playhead,
        .span = 60,
        .ticks = state.ticks,
        .om = .{ .clock = if (state.om.show.clock) .{ .at = stamp } else .off },
    }, .{});
}

//! Sparkline: the history of the gain.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    plot: totemui.readouts.sparkline.Plot = .line,
    om: chrome.Parts(struct { window: bool = false, latest: bool = true, extrema: bool = false }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Plot", &state.plot);
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    totemui.sparkline(@src(), .{
        .samples = &shared.level.samples,
        .plot = state.plot,
        .om = .{
            .window = if (show.window) .{ .value = 10 } else .off,
            .latest = if (show.latest) .on else .off,
            .extrema = if (show.extrema) .on else .off,
        },
    }, .{});
}

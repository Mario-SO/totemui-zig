//! Grid: the point that the pad's specimen moves.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const grid = totemui.readouts.grid;
const bounds: totemui.AxisRange = .{ .min = -64, .max = 64 };

pub const State = struct {
    system: grid.System = .cartesian,
    display: grid.Display = .grid,
    om: chrome.Parts(struct {
        axes: bool = true,
        center: bool = true,
        divisions: bool = true,
        point: bool = false,
        previous: bool = false,
        distance: bool = false,
        trail: bool = false,
        system: bool = false,
    }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "System", &state.system);
    chrome.choices(@src(), "Display", &state.display);
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    totemui.grid(@src(), .{
        .system = state.system,
        .display = state.display,
        .point = shared.point(),
        .previous = shared.previous(),
        .x_range = bounds,
        .y_range = bounds,
        .om = .{
            .axes = show.axes,
            .center = show.center,
            .divisions = show.divisions,
            .point = show.point,
            .previous = show.previous,
            .distance = if (show.distance) .radius else .off,
            .trail = show.trail,
            .system = show.system,
        },
    }, .{ .tag = "specimen-grid" });
}

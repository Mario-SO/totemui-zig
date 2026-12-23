//! MovementTrail: where the pad's specimen has been.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    path: totemui.readouts.movement_trail.Path = .fading,
    om: chrome.Parts(struct { grid: bool = false, points: bool = true, previous: bool = true }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Path", &state.path);
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    totemui.movementTrail(@src(), .{
        .points = &shared.points,
        .path = state.path,
        .om = .{
            .grid = if (show.grid) .on else .off,
            .points = show.points,
            .previous = if (show.previous) .on else .off,
        },
    }, .{});
}

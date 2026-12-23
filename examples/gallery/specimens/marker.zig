//! Marker: the small pictures.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct { shape: totemui.readouts.marker.Shape = .diamond };

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Shape", &state.shape);
    totemui.marker(@src(), .{ .shape = state.shape }, .{});
}

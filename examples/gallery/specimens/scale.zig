//! Scale: numbers along a travel.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    layout: totemui.Orientation = .horizontal,
    divisions: bool = false,
    om: chrome.Parts(struct { labels: bool = true, limits: bool = true, divisions: bool = false }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Layout", &state.layout);
    _ = totemui.toggle(@src(), .{ .label = "DIVISIONS", .checked = &state.divisions }, .{});
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    totemui.scale(@src(), .{
        .orientation = state.layout,
        .om = .{ .labels = show.labels, .limits = show.limits, .divisions = state.divisions or show.divisions },
    }, .{});
}

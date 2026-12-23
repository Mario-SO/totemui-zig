//! Header: the top of an instrument, with the gallery's own frame rate.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;
const keys = @import("face_keys.zig").keys;

pub const State = struct {
    treatment: totemui.readouts.header.Treatment = .inverse,
    om: chrome.Parts(struct { keys: bool = true, status: bool = true, readouts: bool = true }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Style", &state.treatment);
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    totemui.header(@src(), .{
        .title = "TOTEMUI",
        .treatment = state.treatment,
        .om = .{
            .keys = if (show.keys) .{ .with = .{ .keys = &keys } } else .off,
            .status = if (show.status) .{ .text = "READY" } else .off,
            .readouts = if (show.readouts) .{ .with = .{
                .simulation = .{ .number = 15 },
                .motion = .{ .number = shared.clock.fps.rate() },
            } } else .off,
        },
    }, .{ .tag = "specimen-header" });
}

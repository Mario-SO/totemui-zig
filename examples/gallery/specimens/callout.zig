//! Callout: what is known about a signal.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    accent: totemui.readouts.callout.Accent = .neutral,
    third: bool = true,
    om: chrome.Parts(struct { third: bool = true }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Accent", &state.accent);
    _ = totemui.toggle(@src(), .{ .label = "THIRD", .checked = &state.third }, .{});
    chrome.optional(@src(), &state.om);
    totemui.callout(@src(), .{
        .lines = .{ .first = "SIG 35", .second = "SNR -7", .third = "DUR 6.9s" },
        .accent = state.accent,
        .om = .{ .third = if (state.third and state.om.show.third) .on else .off },
    }, .{});
}

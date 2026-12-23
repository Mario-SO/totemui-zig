//! Time: a clock, or a count of seconds taken from the playhead.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

/// 2026-12-19 13:04:32 UTC.
const stamp = 1_797_685_472_000;

pub const State = struct {
    format: std.meta.Tag(totemui.readouts.time.Input) = .clock,
    om: chrome.Parts(struct { label: bool = false, fraction: bool = false }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Format", &state.format);
    chrome.optional(@src(), &state.om);
    const seconds = shared.timeline.playhead;
    totemui.time(@src(), .{
        .value = switch (state.format) {
            .clock => .{ .clock = stamp },
            .relative => .{ .relative = seconds },
            .elapsed => .{ .elapsed = seconds },
            .remaining => .{ .remaining = seconds },
        },
        .om = .{
            .label = if (state.om.show.label) .on else .off,
            .fraction = if (state.om.show.fraction) .on else .off,
        },
    }, .{});
}

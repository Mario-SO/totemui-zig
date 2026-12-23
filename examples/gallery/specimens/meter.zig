//! Meter: the gain as a level.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    orientation: totemui.Orientation = .horizontal,
    fill: totemui.readouts.meter.Fill = .continuous,
    segmented: bool = false,
    om: chrome.Parts(struct { scale: bool = true, threshold: bool = true, peak: bool = true }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Orientation", &state.orientation);
    chrome.choices(@src(), "Fill", &state.fill);
    _ = totemui.toggle(@src(), .{ .label = "SEGMENTED", .checked = &state.segmented }, .{});
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    totemui.meter(@src(), .{
        .value = shared.level.gain,
        .orientation = state.orientation,
        .fill = if (state.segmented) .segmented else state.fill,
        .om = .{
            .scale = if (show.scale) .on else .off,
            .threshold = if (show.threshold) 85 else null,
            .peak = if (show.peak) 90 else null,
        },
    }, .{ .label = .{ .text = "Gain level" } });
    totemui.value(@src(), .{
        .value = .{ .number = shared.level.gain },
        .om = .{ .unit = .{ .text = "%" } },
    }, .{});
}

//! RangeSelector: moves the loop that the timeline specimens share.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    om: chrome.Parts(struct {
        label: bool = false,
        endpoints: bool = false,
        span: bool = false,
        scale: bool = false,
        distribution: bool = false,
        binding: bool = false,
    }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    const show = state.om.show;
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    _ = totemui.rangeSelector(@src(), .{
        .label = "LOOP",
        .value = &shared.timeline.loop,
        .max = 60,
        .min_span = 1,
        .disabled = state.disabled,
        .om = .{
            .label = if (show.label) .on else .off,
            .endpoints = if (show.endpoints) .on else .off,
            .span = if (show.span) .on else .off,
            .scale = if (show.scale) .on else .off,
            .distribution = if (show.distribution) .{ .with = .{ .samples = &shared.level.samples } } else .off,
            .binding = if (show.binding) .{ .with = .{ .input = .key, .keys = &.{ "←", "→" }, .face = .blue } } else .off,
        },
    }, .{ .tag = "specimen-range" });
}

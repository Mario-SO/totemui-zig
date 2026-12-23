//! Scrubber: moves the playhead that the timeline specimens share.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    om: chrome.Parts(struct {
        label: bool = false,
        timecode: bool = false,
        markers: bool = false,
        buffer: bool = false,
        scale: bool = false,
        binding: bool = false,
    }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    const show = state.om.show;
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    _ = totemui.scrubber(@src(), .{
        .label = "SEEK",
        .value = &shared.timeline.playhead,
        .duration = 60,
        .disabled = state.disabled,
        .om = .{
            .label = if (show.label) .on else .off,
            .timecode = if (show.timecode) .on else .off,
            .markers = if (show.markers) .{ .with = &.{
                .{ .time = 12, .shape = .square },
                .{ .time = 36, .shape = .dot },
            } } else .off,
            .buffered_range = if (show.buffer) .{ .with = .{ .start = 0, .end = 48 } } else .off,
            .scale = if (show.scale) .on else .off,
            .binding = if (show.binding) .{ .with = .{ .input = .key, .keys = &.{ "←", "→" }, .face = .blue } } else .off,
        },
    }, .{ .tag = "specimen-scrub" });
}

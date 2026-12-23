//! WheelSelector: a direction, shared with the specimens of its parts.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const directions = @import("../directions.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    om: chrome.Parts(struct { slots: bool = true, needle: bool = true, caption: bool = false }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    const show = state.om.show;
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    _ = totemui.wheelSelector(@src(), .{
        .label = "Direction",
        .items = &directions.items,
        .value = &shared.wheel,
        .disabled = state.disabled,
        .om = .{ .slots = show.slots, .needle = show.needle, .caption = show.caption },
    }, .{ .tag = "specimen-wheel-selector" });
}

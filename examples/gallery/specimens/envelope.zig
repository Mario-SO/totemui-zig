//! Envelope: four stages with their curve.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    om: chrome.Parts(struct { values: bool = false, fill: bool = true }) = .{},
    shape: totemui.signals.envelope.Shape = .{ .attack = 0.08, .decay = 0.35, .sustain = 0.6, .release = 0.7 },
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    _ = totemui.envelope(@src(), .{
        .label = "Amp",
        .value = &state.shape,
        .disabled = state.disabled,
        .om = .{ .values = state.om.show.values, .fill = state.om.show.fill },
    }, .{ .tag = "specimen-env" });
}

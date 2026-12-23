//! Encoder: a mix that turns under the pointer.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    mix: f64 = 0.72,
    om: chrome.Parts(struct {
        label: bool = false,
        value: bool = false,
        secondary: bool = false,
        limits: bool = false,
        step: bool = false,
        delta: bool = false,
        binding: bool = false,
    }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    const show = state.om.show;
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    _ = totemui.encoder(@src(), .{
        .label = "MIX",
        .value = &state.mix,
        .max = 1,
        .step = 0.01,
        .disabled = state.disabled,
        .om = .{
            .label = if (show.label) .on else .off,
            .value = if (show.value) .on else .off,
            .secondary_value = if (show.secondary) .{ .value = 0 } else .off,
            .limits = if (show.limits) .on else .off,
            .step = if (show.step) .on else .off,
            .delta = if (show.delta) .{ .with = .{ .baseline = 0 } } else .off,
            .binding = if (show.binding) .{ .with = .{ .input = .key, .keys = &.{"K"}, .face = .green } } else .off,
        },
    }, .{ .tag = "specimen-encoder" });
}

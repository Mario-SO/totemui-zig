//! Stepper: the step of a sequence.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    om: chrome.Parts(struct {
        label: bool = false,
        limits: bool = false,
        default: bool = false,
        delta: bool = false,
        binding: bool = false,
    }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    const show = state.om.show;
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    _ = totemui.stepper(@src(), .{
        .label = "STEP",
        .value = &shared.count.step,
        .default_value = 8,
        .format = padded,
        .disabled = state.disabled,
        .om = .{
            .label = if (show.label) .on else .off,
            .limits = if (show.limits) .on else .off,
            .default = if (show.default) .on else .off,
            .delta = if (show.delta) .{ .with = .{ .baseline = 8 } } else .off,
            .binding = if (show.binding) .{ .with = .{ .input = .key, .keys = &.{"K"}, .face = .green } } else .off,
        },
    }, .{ .tag = "specimen-stepper" });
}

fn padded(arena: std.mem.Allocator, value: f64) std.mem.Allocator.Error![]const u8 {
    return arena.print("{d:0>2}", .{value});
}

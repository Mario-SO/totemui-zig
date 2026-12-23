//! TextInput: an instruction, written by hand.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    om: chrome.Parts(struct {
        label: bool = false,
        shortcut: bool = false,
        count: bool = false,
        mode: bool = false,
        budget: bool = false,
        target: bool = false,
        last: bool = false,
    }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    const show = state.om.show;
    const instruction = std.mem.sliceTo(&shared.instruction, 0);
    const characters: f64 = @floatFromInt(std.unicode.utf8CountCodepoints(instruction) catch instruction.len);
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    _ = totemui.textInput(@src(), .{
        .label = "Message",
        .value = .{ .buffer = &shared.instruction },
        .disabled = state.disabled,
        .placeholder = "Enter a message",
        .om = .{
            .label = if (show.label) .on else .off,
            .shortcut = if (show.shortcut) .{ .with = .{ .input = .key, .keys = &.{"ENTER"} } } else .off,
            .token_count = if (show.count) .{ .with = .{ .current = characters, .total = 100 } } else .off,
            .mode = if (show.mode) .{ .text = "DRAFT" } else .off,
            .budget = if (show.budget) .{ .with = .{ .value = characters } } else .off,
            .target = if (show.target) .{ .text = "TOTEMUI" } else .off,
            .last_submission = if (show.last) .{ .with = .{ .value = .{ .elapsed = 0 } } } else .off,
        },
    }, .{ .tag = "specimen-text-input" });
}

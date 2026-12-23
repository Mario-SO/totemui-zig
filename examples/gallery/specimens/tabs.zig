//! Tabs: three views of a channel.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    bank: []const u8 = "levels",
};

const banks = [_]totemui.signals.tabs.Tab{
    .{ .id = "levels", .label = "LEVELS" },
    .{ .id = "events", .label = "EVENTS", .count = 3 },
    .{ .id = "notes", .label = "NOTES" },
};
const contents = std.StaticStringMap([]const u8).initComptime(.{
    .{ "levels", "PEAK -6 DB" },
    .{ "events", "3 CLIPS SINCE 13:04" },
    .{ "notes", "TRIM THE LOW END" },
});

pub fn draw(state: *State, _: *Shared) void {
    chrome.disabled(@src(), &state.disabled);
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    const tabs = totemui.tabs(@src(), .{
        .label = "Channel",
        .tabs = &banks,
        .value = &state.bank,
        .disabled = state.disabled,
    }, .{ .tag = "specimen-tabs" });
    defer tabs.deinit();
    totemui.label(@src(), .{ .text = contents.get(state.bank).? }, .{});
}

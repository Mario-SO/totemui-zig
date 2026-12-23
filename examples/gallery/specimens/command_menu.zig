//! CommandMenu: commands to find by name, and the last one that ran.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const Command = totemui.signals.command_menu.Command;

pub const State = struct {
    disabled: bool = false,
    ran: []const u8 = "NONE",
};

const commands = [_]Command{
    .{ .id = "play", .label = "PLAY", .group = "TRANSPORT", .keys = &.{"SPACE"}, .face = .green },
    .{ .id = "loop", .label = "TOGGLE LOOP", .group = "TRANSPORT", .keys = &.{"L"} },
    .{ .id = "mute", .label = "MUTE TRACK", .group = "TRACK", .keys = &.{"M"}, .face = .red },
    .{ .id = "copy", .label = "DUPLICATE TRACK", .group = "TRACK", .keywords = "copy", .keys = &.{ "⌘", "D" } },
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.disabled(@src(), &state.disabled);
    {
        const specimen = chrome.specimen(@src());
        defer specimen.deinit();
        const result = totemui.commandMenu(@src(), .{
            .label = "Commands",
            .commands = &commands,
            .disabled = state.disabled,
        }, .{ .tag = "specimen-command-menu" });
        if (result.selected) |id| state.ran = id;
    }
    chrome.note(@src(), chrome.print("RAN {s}", .{std.ascii.allocUpperString(
        totemui.dvui.currentWindow().arena(),
        state.ran,
    ) catch state.ran}));
}

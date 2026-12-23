//! Tree: tracks in groups.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const Node = totemui.signals.tree.Node;

pub const State = struct {
    disabled: bool = false,
    selected: ?[]const u8 = "kick",
    om: chrome.Parts(struct { guides: bool = true, notes: bool = true }) = .{},
};

const nodes = [_]Node{
    .{ .id = "drums", .label = "DRUMS", .note = "3", .children = &.{
        .{ .id = "kick", .label = "KICK" },
        .{ .id = "snare", .label = "SNARE" },
        .{ .id = "hat", .label = "HAT", .tone = .pink, .note = "NEW" },
    } },
    .{ .id = "synths", .label = "SYNTHS", .note = "1", .children = &.{.{ .id = "lead", .label = "LEAD" }} },
    .{ .id = "master", .label = "MASTER" },
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    _ = totemui.tree(@src(), .{
        .label = "Tracks",
        .nodes = &nodes,
        .selected = &state.selected,
        .expanded = .{ .initially = &.{"drums"} },
        .disabled = state.disabled,
        .om = .{ .guides = state.om.show.guides, .notes = state.om.show.notes },
    }, .{ .tag = "specimen-tree" });
}

//! WheelSlot: the direction that the wheel's specimens point at.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const directions = @import("../directions.zig");
const Shared = @import("../shared.zig").Shared;

const wheel_slot = totemui.readouts.wheel_slot;
const Item = totemui.readouts.idea_wheel.Item;

pub const State = struct {
    state: wheel_slot.State = .selected,
    edge: wheel_slot.Edge = .square,
    pinned: bool = false,
    om: chrome.Parts(struct { pinned: bool = false }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "State", &state.state);
    chrome.choices(@src(), "Edge", &state.edge);
    _ = totemui.toggle(@src(), .{ .label = "PINNED", .checked = &state.pinned }, .{});
    chrome.optional(@src(), &state.om);
    const index = Item.find(&directions.items, shared.wheel) orelse 0;
    totemui.wheelSlot(@src(), .{
        .label = directions.items[index].label,
        .state = state.state,
        .edge = state.edge,
        .om = .{ .pinned = state.pinned or state.om.show.pinned },
    }, .{});
}

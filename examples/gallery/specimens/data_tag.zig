//! DataTag: an idea and its score.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    state: totemui.readouts.data_tag.State = .selected,
    om: chrome.Parts(struct { value: bool = true, leader: bool = true }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "State", &state.state);
    chrome.optional(@src(), &state.om);
    totemui.dataTag(@src(), .{
        .title = "IDEA 05",
        .value = .{ .number = 85 },
        .state = state.state,
        .om = .{
            .value = if (state.om.show.value) .on else .off,
            .leader = state.om.show.leader,
        },
    }, .{});
}

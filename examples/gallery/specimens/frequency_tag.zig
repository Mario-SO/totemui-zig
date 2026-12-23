//! FrequencyTag: a channel of the band.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    state: totemui.readouts.frequency_tag.State = .selected,
    om: chrome.Parts(struct { leader: bool = true }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "State", &state.state);
    chrome.optional(@src(), &state.om);
    totemui.frequencyTag(@src(), .{
        .frequency = "120.10",
        .state = state.state,
        .om = .{ .leader = state.om.show.leader },
    }, .{});
}

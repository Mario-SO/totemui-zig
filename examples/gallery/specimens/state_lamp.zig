//! StateLamp: follows the switch's specimen until you choose a state of your own.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const Lamp = totemui.readouts.state_lamp.State;

pub const State = struct {
    choice: ?Lamp = null,
    /// The switch as the lamp last saw it. A change there clears a choice of on or off here.
    active: bool = true,
    om: chrome.Parts(struct { word: bool = true, elapsed: bool = false }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    if (state.active != shared.active) {
        state.active = shared.active;
        if (state.choice == .on or state.choice == .off) state.choice = null;
    }
    const followed: Lamp = if (shared.active) .on else .off;
    var lamp = state.choice orelse followed;
    const shown = lamp;
    chrome.choices(@src(), "State", &lamp);
    if (lamp != shown) state.choice = lamp;
    chrome.optional(@src(), &state.om);
    totemui.stateLamp(@src(), .{
        .state = lamp,
        .om = .{
            .word = state.om.show.word,
            .elapsed = if (state.om.show.elapsed) .{ .value = 0 } else .off,
        },
    }, .{});
}

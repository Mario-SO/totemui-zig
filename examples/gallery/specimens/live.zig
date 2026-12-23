//! Live: follows the transport until you choose a state of your own.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const Playback = @import("../shared.zig").Playback;
const Activity = totemui.readouts.live.State;

pub const State = struct {
    choice: ?Activity = null,
    /// The transport as this specimen last saw it. A change there clears the choice.
    playback: Playback = .paused,
    om: chrome.Parts(struct { word: bool = true }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    const playback = shared.timeline.playback;
    if (state.playback != playback) {
        state.playback = playback;
        state.choice = null;
    }
    const followed: Activity = switch (playback) {
        .playing => .live,
        .paused => .held,
        .stopped => .offline,
    };
    var activity = state.choice orelse followed;
    const shown = activity;
    chrome.choices(@src(), "State", &activity);
    if (activity != shown) state.choice = activity;
    chrome.optional(@src(), &state.om);
    totemui.live(@src(), .{ .state = activity, .om = .{ .word = state.om.show.word } }, .{});
}

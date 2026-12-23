//! Transport: plays, stops and nudges the playhead that the timeline specimens share.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    om: chrome.Parts(struct {
        status: bool = false,
        clock: bool = false,
        speed: bool = false,
        progress: bool = false,
        binding: bool = false,
    }) = .{},
};

const duration = 60;

pub fn draw(state: *State, shared: *Shared) void {
    const timeline = &shared.timeline;
    chrome.choices(@src(), "Playback", &timeline.playback);
    chrome.signal(@src(), &state.disabled, &state.om);
    const show = state.om.show;
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    const result = totemui.transport(@src(), .{
        .label = "Playback",
        .playback = timeline.playback,
        .position = timeline.playhead,
        .duration = duration,
        .disabled = state.disabled,
        .om = .{
            .status = if (show.status) .on else .off,
            .clock = if (show.clock) .on else .off,
            .speed = if (show.speed) .{ .rate = 1 } else .off,
            .progress = if (show.progress) .on else .off,
            .binding = if (show.binding) .{ .with = .{ .input = .key, .keys = &.{"SPACE"}, .face = .green } } else .off,
        },
    }, .{ .tag = "specimen-transport" });
    switch (result.command orelse return) {
        .forward => timeline.playhead = @min(duration, timeline.playhead + 1),
        .back => timeline.playhead = @max(0, timeline.playhead - 1),
        .play => timeline.playback = .playing,
        .pause => timeline.playback = .paused,
        .stop => {
            timeline.playback = .stopped;
            timeline.playhead = 0;
        },
    }
}

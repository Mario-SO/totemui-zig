//! Waveform: a minute of plucks under the shared playhead.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    range: enum { whole, selected } = .whole,
    clip: [6000]f32 = undefined,
    recorded: bool = false,
};

pub fn draw(state: *State, shared: *Shared) void {
    if (!state.recorded) record(&state.clip);
    state.recorded = true;
    chrome.choices(@src(), "Range", &state.range);
    totemui.waveform(@src(), .{
        .samples = &state.clip,
        .duration = 60,
        .position = shared.timeline.playhead,
        .selection = switch (state.range) {
            .whole => null,
            .selected => shared.timeline.loop,
        },
    }, .{});
}

fn record(clip: *[6000]f32) void {
    for (clip, 0..) |*sample, i| {
        const time: f32 = @floatFromInt(i);
        const since: f32 = @floatFromInt(i % 1500);
        const gain: f32 = if (i < 3000) 0.9 else 0.6;
        sample.* = @sin(time * 0.9) * @exp(-since / 420) * gain;
    }
}

//! EventLanes: a minute of drums under the shared playhead.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const lanes = totemui.readouts.event_lanes;

pub const State = struct {
    density: lanes.Density = .full,
    om: chrome.Parts(struct { playhead: bool = true, labels: bool = true }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Density", &state.density);
    chrome.optional(@src(), &state.om);
    totemui.eventLanes(@src(), .{
        .tracks = &tracks,
        .window = .{ .start = 0, .end = 60 },
        .density = state.density,
        .om = .{
            .playhead = if (state.om.show.playhead) .{ .with = .{ .at = shared.timeline.playhead } } else .off,
            .labels = state.om.show.labels,
        },
    }, .{});
}

pub const tracks = [_]lanes.Track{
    .{ .id = "kick", .label = "KCK", .events = &hits(&.{ 4, 12, 20, 28, 36, 44, 52 }, .square, null) },
    .{ .id = "snare", .label = "SNR", .events = &hits(&.{ 8, 16, 32, 40, 56 }, .dot, null) },
    .{ .id = "hat", .label = "HAT", .events = &hats },
    .{ .id = "cue", .label = "CUE", .events = &hits(&.{ 12, 36, 53 }, .dot, .green) },
};

const hats = hats: {
    var events: [29]lanes.Event = undefined;
    for (&events, 0..) |*event, i| event.* = .{ .time = 2 * (i + 1), .shape = .tick, .detail = i % 4 != 3 };
    break :hats events;
};

fn hits(comptime times: []const f64, shape: totemui.readouts.marker.Shape, tone: ?totemui.Tone) [times.len]lanes.Event {
    var events: [times.len]lanes.Event = undefined;
    for (&events, times) |*event, time| event.* = .{ .time = time, .shape = shape, .tone = tone };
    return events;
}

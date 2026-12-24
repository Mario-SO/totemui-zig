//! A recording: where it plays, what it loops and the commands for both.
const std = @import("std");
const totemui = @import("totemui");
const Timeline = @import("../shared.zig").Shared.Timeline;

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

pub const Props = struct {
    timeline: *Timeline,
    looping: bool = true,
    clock: *totemui.Clock,
};

pub const duration = 60;

pub fn draw(src: std.lang.SourceLocation, props: Props) void {
    const timeline = props.timeline;
    // The playhead moves with the clock. Seeking keeps its own resolution of a second.
    if (timeline.playback == .playing) advance(timeline, props.looping, props.clock.tick(.motion));

    const editor = if (dvui.parentGet().data().contentRect().w < 387)
        layout.column(src, .{ .gap = 24 }, .{})
    else
        layout.row(src, .{ .gap = 32 }, .{});
    defer editor.deinit();
    {
        const rails = layout.column(@src(), .{ .gap = 12 }, .{});
        defer rails.deinit();
        var position = timeline.playhead;
        const sought = totemui.scrubber(@src(), .{
            .label = "SEEK",
            .value = &position,
            .duration = duration,
            .om = .{
                .label = .on,
                .scale = .on,
                .buffered_range = .{ .with = .{ .start = 0, .end = 48 } },
                .markers = .{ .with = &.{
                    .{ .time = 12, .shape = .square },
                    .{ .time = 36, .shape = .dot },
                    .{ .time = 53, .shape = .tick },
                } },
            },
        }, .{ .tag = "recipe-seek" });
        if (sought.changed) seek(timeline, position);
        _ = totemui.rangeSelector(@src(), .{
            .label = "LOOP",
            .value = &timeline.loop,
            .max = duration,
            .min_span = 1,
            .om = .{ .label = .on, .endpoints = .on, .span = .on },
        }, .{ .tag = "recipe-range" });
    }
    const result = totemui.transport(@src(), .{
        .label = "Playback",
        .position = timeline.playhead,
        .duration = duration,
        .playback = timeline.playback,
        .om = .{
            .status = .on,
            .clock = .on,
            .speed = .{ .rate = 1 },
            .progress = .on,
            .binding = .{ .with = .{ .input = .key, .keys = &.{"SPACE"}, .face = .green } },
        },
    }, .{ .tag = "recipe-transport" });
    if (result.command) |action| command(timeline, props.looping, action);
}

fn seek(timeline: *Timeline, next: f64) void {
    timeline.playback = .paused;
    timeline.playhead = std.math.clamp(next, 0, duration);
}

fn command(timeline: *Timeline, looping: bool, action: totemui.signals.transport.Command) void {
    const loop = timeline.loop;
    switch (action) {
        .forward => seek(timeline, timeline.playhead + 1),
        .back => seek(timeline, timeline.playhead - 1),
        .play => {
            if (looping and (timeline.playhead < loop.start or timeline.playhead >= loop.end)) {
                timeline.playhead = loop.start;
            } else if (timeline.playhead >= duration) timeline.playhead = 0;
            timeline.playback = .playing;
        },
        .pause => timeline.playback = .paused,
        .stop => {
            timeline.playhead = 0;
            timeline.playback = .stopped;
        },
    }
}

fn advance(timeline: *Timeline, looping: bool, ms: f64) void {
    if (ms == 0) return;
    const loop = timeline.loop;
    const next = timeline.playhead + ms / std.time.ms_per_s;
    if (looping and next < loop.start) {
        timeline.playhead = loop.start;
    } else if (looping and next >= loop.end) {
        timeline.playhead = loop.start + @mod(next - loop.end, loop.end - loop.start);
    } else if (next >= duration) {
        seek(timeline, duration);
    } else timeline.playhead = next;
}

test "playback stays in the loop, or stops at the end" {
    var timeline: Timeline = .{ .playhead = 35.9, .playback = .playing };
    advance(&timeline, true, 200);
    try std.testing.expectApproxEqAbs(12.1, timeline.playhead, 1e-9);
    timeline.playhead = 59.9;
    advance(&timeline, false, 200);
    try std.testing.expectEqual(duration, timeline.playhead);
    try std.testing.expectEqual(.paused, timeline.playback);
}

test "play starts inside the loop, and stop returns to the start" {
    var timeline: Timeline = .{ .playhead = 48 };
    command(&timeline, true, .play);
    try std.testing.expectEqual(12, timeline.playhead);
    timeline.playhead = duration;
    command(&timeline, false, .play);
    try std.testing.expectEqual(0, timeline.playhead);
    command(&timeline, false, .back);
    try std.testing.expectEqual(0, timeline.playhead);
    try std.testing.expectEqual(.paused, timeline.playback);
    command(&timeline, false, .stop);
    try std.testing.expectEqual(.stopped, timeline.playback);
}

//! State that several specimens show at once, so that moving a fader moves the meter next to it.
const std = @import("std");
const totemui = @import("totemui");
const View = @import("views.zig").View;

const Point = totemui.Point;

pub const Playback = totemui.signals.transport.Playback;

/// The specimens that a reset of any one of them brings back.
pub const Group = enum { level, toggle, spatial, timeline, count, wheel, text };

pub const Shared = struct {
    /// A view that a specimen asks to open.
    open: ?View = null,
    clock: totemui.Clock = .init(.fps15),
    level: Level = .{},
    active: bool = true,
    points: [movement.len]Point = movement,
    timeline: Timeline = .{},
    count: Count = .{},
    wheel: []const u8 = "expand",
    instruction: [256]u8 = seedInstruction(),

    pub const Level = struct {
        gain: f64 = 70,
        samples: [seed_samples.len]f64 = seed_samples,
        output: f64 = 50,
        baseline: f64 = 50,

        /// Add the current gain to the history. Call it when the gain changes.
        pub fn record(level: *Level) void {
            const last = level.samples.len - 1;
            if (level.samples[last] == level.gain) return;
            @memmove(level.samples[0..last], level.samples[1..]);
            level.samples[last] = level.gain;
        }
    };

    pub const Timeline = struct {
        playhead: f64 = 24,
        loop: totemui.Interval = .{ .start = 12, .end = 36 },
        playback: Playback = .paused,
    };

    pub const Count = struct { step: f64 = 8, hits: f64 = 0, used: f64 = 700 };

    pub fn point(shared: *const Shared) Point {
        return shared.points[shared.points.len - 1];
    }

    pub fn previous(shared: *const Shared) Point {
        return shared.points[shared.points.len - 2];
    }

    pub fn move(shared: *Shared, next: Point) void {
        if (std.meta.eql(next, shared.point())) return;
        const last = shared.points.len - 1;
        @memmove(shared.points[0..last], shared.points[1..]);
        shared.points[last] = next;
    }

    pub fn reset(shared: *Shared, group: Group) void {
        const seed: Shared = .{};
        switch (group) {
            .level => shared.level = seed.level,
            .toggle => shared.active = seed.active,
            .spatial => shared.points = seed.points,
            .timeline => shared.timeline = seed.timeline,
            .count => shared.count = seed.count,
            .wheel => shared.wheel = seed.wheel,
            .text => shared.instruction = seed.instruction,
        }
    }
};

const seed_samples = [_]f64{
    38, 42, 32, 35, 48, 52, 45, 45, 60, 80, 68, 35, 18, 25, 40, 45, 35, 50, 60, 52, 65, 90, 78, 62, 65, 55, 60, 70,
};

pub const movement = [_]Point{
    .{ .x = -46, .y = -26 }, .{ .x = -39, .y = -13 }, .{ .x = -30, .y = -5 }, .{ .x = -14, .y = -1 },
    .{ .x = 3, .y = -5 },    .{ .x = 13, .y = -20 },  .{ .x = 6, .y = -35 },  .{ .x = -11, .y = -36 },
    .{ .x = -24, .y = -20 }, .{ .x = -20, .y = 1 },   .{ .x = -2, .y = 19 },  .{ .x = 22, .y = 18 },
    .{ .x = 39, .y = 5 },    .{ .x = 35, .y = -11 },  .{ .x = 25, .y = -8 },  .{ .x = 17, .y = 12 },
    .{ .x = 25, .y = 32 },   .{ .x = 39, .y = 41 },
};

fn seedInstruction() [256]u8 {
    var buffer: [256]u8 = @splat(0);
    const text = "Use shorter steps.";
    @memcpy(buffer[0..text.len], text);
    return buffer;
}

test "the history keeps its length and skips repeats" {
    var level: Shared.Level = .{};
    level.record();
    try std.testing.expectEqual(38, level.samples[0]);
    level.gain = 71;
    level.record();
    try std.testing.expectEqual(42, level.samples[0]);
    try std.testing.expectEqual(71, level.samples[level.samples.len - 1]);
}

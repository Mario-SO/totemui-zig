//! A point that traces a spiral without end, and the trail that it leaves.
const std = @import("std");
const totemui = @import("totemui");
const motion = @import("../consoles/motion.zig");
const seed = @import("../shared.zig").movement;
const Recent = @import("../consoles/bounded.zig").Recent;

const Point = totemui.Point;

// Round the far corner, then trace the same curls on the way back.
const loop = loop: {
    const outward = seed ++ [_]Point{.{ .x = 50, .y = 41 }};
    var inward = outward;
    for (&inward) |*point| point.* = .{ .x = -point.x, .y = -point.y };
    break :loop outward ++ inward;
};

/// Milliseconds from one point of the loop to the next.
const interval = 200;
/// How long a point stays on the trail.
const duration = (seed.len - 1) * interval;
/// More than one point per frame of the fastest clock, for that long.
const limit = 256;

fn positionAt(ms: f64) Point {
    const phase = ms / interval;
    const index = @floor(phase);
    const t = phase - index;
    const from: usize = @intFromFloat(@mod(index, loop.len));
    const a = loop[from];
    const b = loop[(from + 1) % loop.len];
    return .{ .x = motion.round(a.x + (b.x - a.x) * t), .y = motion.round(a.y + (b.y - a.y) * t) };
}

pub const Spiral = struct {
    elapsed: f64 = duration,
    /// Where the spiral has been, and when.
    history: Recent(Sample, limit) = .of(&recorded),
    /// What the pad shows: the history, until someone moves the point.
    points: Recent(Point, limit) = .of(&seed),
    /// The point rests while the pad has the focus.
    held: bool = false,

    const Sample = struct { point: Point, time: f64 };
    const recorded = recorded: {
        var list: [seed.len]Sample = undefined;
        for (&list, seed, 0..) |*sample, place, i| sample.* = .{ .point = place, .time = i * interval };
        break :recorded list;
    };

    pub fn point(spiral: *const Spiral) Point {
        return spiral.points.last().?;
    }

    pub fn advance(spiral: *Spiral, ms: f64) void {
        if (spiral.held or ms <= 0) return;
        // Sample only the tip. A recorded point stays fixed until it ages out.
        spiral.elapsed += ms;
        const next = positionAt(spiral.elapsed);
        if (std.meta.eql(next, spiral.history.last().?.point)) return;
        var aged: usize = 0;
        for (spiral.history.items()) |sample| aged += @intFromBool(sample.time < spiral.elapsed - duration);
        spiral.history.drop(aged);
        spiral.history.push(.{ .point = next, .time = spiral.elapsed });
        spiral.points = .{};
        for (spiral.history.items()) |sample| spiral.points.push(sample.point);
    }

    /// Someone put the point somewhere.
    pub fn move(spiral: *Spiral, next: Point) void {
        if (std.meta.eql(next, spiral.point())) return;
        spiral.points.drop(1);
        spiral.points.push(next);
    }
};

test "the tip moves and the trail behind it stays" {
    var spiral: Spiral = .{};
    const start = spiral.point();
    for (0..6) |_| spiral.advance(1000.0 / 15.0);
    try std.testing.expect(!std.meta.eql(start, spiral.point()));
    // Two old points aged out. The next ones are the seed's.
    try std.testing.expectEqualSlices(Point, seed[2..], spiral.points.items()[0 .. seed.len - 2]);
}

test "the loop closes" {
    try std.testing.expectEqual(seed[0], positionAt(0));
    try std.testing.expectEqual(seed[0], positionAt(loop.len * interval));
    try std.testing.expectEqual(Point{ .x = 46, .y = 26 }, positionAt((seed.len + 1) * interval));
}

test "a held point stays where it was put, and the spiral resumes from its own place" {
    var spiral: Spiral = .{ .held = true };
    spiral.move(.{ .x = 1, .y = 2 });
    spiral.advance(1000);
    try std.testing.expectEqual(Point{ .x = 1, .y = 2 }, spiral.point());
    try std.testing.expectEqual(seed.len, spiral.points.len);
    spiral.held = false;
    spiral.advance(interval / 2);
    try std.testing.expectEqual(Point{ .x = 45, .y = 41 }, spiral.point());
}

test "the fastest clock never fills the history" {
    var spiral: Spiral = .{};
    for (0..2000) |_| {
        spiral.advance(1000.0 / 60.0);
        try std.testing.expect(spiral.points.len < limit);
    }
}

//! Points on a square plot, and the pixel paths between them.
const std = @import("std");
const types = @import("../types.zig");
const range = @import("range.zig");

const AxisRange = types.AxisRange;
const Point = types.Point;

pub const Pixel = struct { x: i32, y: i32 };
pub const Error = range.Error || error{InvalidBounds};

pub const pad_range: AxisRange = .{ .min = -64, .max = 64, .step = 1 };
pub const plot_size = 128;

fn fractionOf(value: f64, axis: AxisRange) Error!f64 {
    const span = axis.max - axis.min;
    if (!(span > 0 and std.math.isFinite(span) and std.math.isFinite(value))) return error.InvalidBounds;
    return std.math.clamp((value - axis.min) / span, 0, 1);
}

/// Preserve the origin and clip the far edge to the last visible pixel. Positive Y is up.
pub fn project(point: Point, x_range: AxisRange, y_range: AxisRange, size: u31) Error!Pixel {
    const extent: f64 = @floatFromInt(size);
    const x = range.round(extent * try fractionOf(point.x, x_range));
    const y = range.round(extent * (1 - try fractionOf(point.y, y_range)));
    return .{ .x = @intFromFloat(@min(extent - 1, x)), .y = @intFromFloat(@min(extent - 1, y)) };
}

/// Map a pointer position, in plot pixels, back into the same axes.
pub fn unproject(pixel: Point, x_range: AxisRange, y_range: AxisRange, size: u31) Error!Point {
    const extent: f64 = @floatFromInt(size);
    return .{
        .x = try valueAt(pixel.x / extent, x_range),
        .y = try valueAt((extent - pixel.y) / extent, y_range),
    };
}

fn valueAt(fraction: f64, axis: AxisRange) Error!f64 {
    return range.setting(axis.min + (axis.max - axis.min) * fraction, axis.min, axis.max, axis.step);
}

/// Walk the pixels of a path. Bresenham segments keep a one-pixel path sharp even when a trail
/// doubles back. `step` counts along the whole path, for dashes and fades.
pub const PathIterator = struct {
    points: []const Pixel,
    segment: usize = 0,
    x: i32 = 0,
    y: i32 = 0,
    slope_error: i32 = 0,
    step: usize = 0,
    state: enum { start, walk } = .start,

    pub const Dot = struct { x: i32, y: i32, step: usize };

    pub fn next(path: *PathIterator) ?Dot {
        if (path.segment + 1 >= path.points.len) return null;
        const from = path.points[path.segment];
        const to = path.points[path.segment + 1];
        const dx: i32 = @intCast(@abs(to.x - from.x));
        const dy: i32 = @intCast(@abs(to.y - from.y));
        if (path.state == .start) {
            path.x = from.x;
            path.y = from.y;
            path.slope_error = dx - dy;
            path.state = .walk;
        } else {
            path.step += 1;
            const twice = 2 * path.slope_error;
            if (twice >= -dy) {
                path.slope_error -= dy;
                path.x += if (from.x < to.x) 1 else -1;
            }
            if (twice <= dx) {
                path.slope_error += dx;
                path.y += if (from.y < to.y) 1 else -1;
            }
        }
        const dot: Dot = .{ .x = path.x, .y = path.y, .step = path.step };
        if (path.x == to.x and path.y == to.y) {
            path.segment += 1;
            path.state = .start;
        }
        return dot;
    }
};

test "the origin projects to the center and the far edges stay visible" {
    try std.testing.expectEqual(Pixel{ .x = 64, .y = 64 }, try project(.{ .x = 0, .y = 0 }, pad_range, pad_range, plot_size));
    try std.testing.expectEqual(Pixel{ .x = 127, .y = 0 }, try project(.{ .x = 64, .y = 64 }, pad_range, pad_range, plot_size));
    try std.testing.expectError(error.InvalidBounds, project(.{ .x = 0, .y = 0 }, .{ .min = 1, .max = 1 }, pad_range, plot_size));
}

test "a pointer maps back to the same point" {
    const point = try unproject(.{ .x = 96, .y = 32 }, pad_range, pad_range, plot_size);
    try std.testing.expectEqual(Point{ .x = 32, .y = 32 }, point);
}

test "a path touches every pixel once per segment" {
    var path: PathIterator = .{ .points = &.{ .{ .x = 0, .y = 0 }, .{ .x = 3, .y = 1 }, .{ .x = 3, .y = 3 } } };
    var count: usize = 0;
    var last: PathIterator.Dot = undefined;
    while (path.next()) |dot| : (count += 1) last = dot;
    try std.testing.expectEqual(7, count);
    try std.testing.expectEqual(PathIterator.Dot{ .x = 3, .y = 3, .step = 5 }, last);
}

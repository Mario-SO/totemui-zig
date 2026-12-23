//! Samples drawn as whole pixels: a connected trace and the dither below it.
const std = @import("std");
const range = @import("range.zig");

pub const Plot = enum { line, stepped, bars, filled };
pub const Dot = struct { x: i32, y: i32, value: f64 };
pub const Error = error{ InvalidBounds, OutOfMemory };

/// One pixel column of a trace. A connected trace occupies one vertical interval per column, even
/// when many samples fall on the same x, so both ends of each spike survive.
pub const Column = struct {
    top: i32,
    /// The first row below the trace.
    end: i32,
    /// Where the dither starts.
    fill: i32,

    pub fn empty(column: Column) bool {
        return column.end <= column.top;
    }
};

pub const Trace = struct {
    columns: []const Column = &.{},
    low: ?Dot = null,
    high: ?Dot = null,
    latest: ?Dot = null,
    count: usize = 0,
};

pub const Frame = struct { min: f64, max: f64, width: u31, height: u31 };

/// Samples that are not finite leave a gap in the count, not in the line.
pub fn project(arena: std.mem.Allocator, samples: []const f64, plot: Plot, frame: Frame) Error!Trace {
    const min = frame.min;
    const max = frame.max;
    if (!(std.math.isFinite(min) and std.math.isFinite(max) and min < max)) return error.InvalidBounds;

    const width: i32 = frame.width;
    const height: i32 = frame.height;
    const columns = try arena.alloc(Column, frame.width);
    @memset(columns, .{ .top = height, .end = 0, .fill = height - 1 });

    var trace: Trace = .{ .columns = columns };
    const room: f64 = @floatFromInt(width - 3);
    const spacing = if (samples.len > 1) room / @as(f64, @floatFromInt(samples.len - 1)) else room;
    const rise: f64 = @floatFromInt(height - 7);

    for (samples, 0..) |value, i| {
        if (!std.math.isFinite(value)) continue;
        trace.count += 1;
        const x = if (samples.len == 1) width - 2 else 1 + whole(@as(f64, @floatFromInt(i)) * spacing);
        const fraction = std.math.clamp((value - min) / (max - min), 0, 1);
        const y = whole(@as(f64, @floatFromInt(height - 4)) - fraction * rise);
        const dot: Dot = .{ .x = x, .y = y, .value = value };
        if (trace.low == null or value < trace.low.?.value) trace.low = dot;
        if (trace.high == null or value > trace.high.?.value) trace.high = dot;

        mark(columns, x, y);
        if (plot == .bars) {
            if (spacing >= 4) {
                mark(columns, x - 1, y);
                mark(columns, x + 1, y);
            }
        } else if (trace.latest) |latest| {
            connect(columns, latest, dot, plot);
        }
        trace.latest = dot;
    }

    if (plot == .bars) for (columns) |*column| {
        if (!column.empty()) column.end = height - 1;
    };
    return trace;
}

fn connect(columns: []Column, from: Dot, to: Dot, plot: Plot) void {
    const dx = to.x - from.x;
    const dy = to.y - from.y;
    if (plot == .stepped) {
        var x = from.x + 1;
        while (x <= to.x) : (x += 1) mark(columns, x, from.y);
        return;
    }
    // Round distance along the dominant axis, breaking ties toward the next point.
    const steps: i32 = @max(dx, @as(i32, @intCast(@abs(dy))));
    var j: i32 = 1;
    while (j < steps) : (j += 1) {
        const across = ratio(j * dx, steps);
        const down = ratio(j * @as(i32, @intCast(@abs(dy))), steps);
        mark(columns, from.x + across, from.y + std.math.sign(dy) * down);
    }
    if (plot != .filled) return;
    j = 0;
    while (j < dx) : (j += 1) {
        const y = @as(f64, @floatFromInt(from.y)) + @as(f64, @floatFromInt(j * dy)) / @as(f64, @floatFromInt(dx));
        columns[@intCast(from.x + j)].fill = whole(y) + 2;
    }
}

fn mark(columns: []Column, x: i32, y: i32) void {
    const column = &columns[@intCast(x)];
    column.top = @min(column.top, y);
    column.end = @max(column.end, y + 1);
}

fn ratio(numerator: i32, denominator: i32) i32 {
    return whole(@as(f64, @floatFromInt(numerator)) / @as(f64, @floatFromInt(denominator)));
}

fn whole(value: f64) i32 {
    return @intFromFloat(range.round(value));
}

test "a line touches every column between its samples" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const trace = try project(arena.allocator(), &.{ 0, 100, 50 }, .line, .{ .min = 0, .max = 100, .width = 33, .height = 27 });
    try std.testing.expectEqual(3, trace.count);
    try std.testing.expectEqual(Dot{ .x = 1, .y = 23, .value = 0 }, trace.low.?);
    try std.testing.expectEqual(Dot{ .x = 16, .y = 3, .value = 100 }, trace.high.?);
    try std.testing.expectEqual(Dot{ .x = 31, .y = 13, .value = 50 }, trace.latest.?);
    for (trace.columns[1..32]) |column| try std.testing.expect(!column.empty());
    try std.testing.expect(trace.columns[0].empty() and trace.columns[32].empty());
}

test "bars reach the floor and are three pixels wide when there is room" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const trace = try project(arena.allocator(), &.{ 50, 50 }, .bars, .{ .min = 0, .max = 100, .width = 16, .height = 12 });
    for (trace.columns[0..3]) |column| try std.testing.expectEqual(11, column.end);
    try std.testing.expect(trace.columns[3].empty());
}

test "samples that are not finite are skipped" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const nan = std.math.nan(f64);
    const trace = try project(arena.allocator(), &.{ nan, 3, nan }, .line, .{ .min = 0, .max = 10, .width = 16, .height = 12 });
    try std.testing.expectEqual(1, trace.count);
    try std.testing.expectError(error.InvalidBounds, project(arena.allocator(), &.{}, .line, .{ .min = 1, .max = 1, .width = 16, .height = 12 }));
}

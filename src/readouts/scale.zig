//! Ticks and numbers along a travel.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const contract = @import("../internal/contract.zig");
const number = @import("../internal/number.zig");
const pixels = @import("../internal/pixels.zig");
const range = @import("../internal/range.zig");
const text = @import("../internal/text.zig");
const Frame = @import("../internal/frame.zig").Frame;

pub const Reading = struct {
    min: f64,
    max: f64,
    orientation: types.Orientation,
    ticks: []const f64,
};

/// Null leaves the choice to the component: a Scale shows its limits and labels, and a Meter
/// hides the labels of its own.
pub const Om = struct {
    /// Numbers at both ends.
    limits: ?bool = null,
    /// Numbers in between.
    labels: ?bool = null,
    /// Short ticks halfway between the others.
    divisions: bool = false,
};

pub const Props = struct {
    min: f64 = 0,
    max: f64 = 100,
    orientation: types.Orientation = .horizontal,
    /// Null marks every quarter, or every power of ten on a log curve.
    ticks: ?[]const f64 = null,
    /// Spacing of the values.
    curve: types.Curve = .linear,
    /// Travel in whole pixels. Null is 181, or the length of the control that owns the scale.
    length: ?f64 = null,
    format: ?number.Format = null,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const line = 13;
const ticks_width = 6;
const gap = 3;
const least_number_width = 24;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const arena = dvui.currentWindow().arena();
    contract.require("scale", std.math.isFinite(props.min) and std.math.isFinite(props.max) and
        props.min < props.max, "expected finite bounds with min < max");
    const values = contract.check("scale", if (props.ticks) |ticks|
        visible(arena, ticks, props.min, props.max)
    else
        automatic(arena, props.min, props.max, props.curve));
    const reading: Reading = .{
        .min = props.min,
        .max = props.max,
        .orientation = props.orientation,
        .ticks = values,
    };
    var frame: Frame(Reading) = .init(src, "Scale", props.regions, reading, opts);
    defer frame.deinit();

    const rail: i32 = contract.check("scale", range.pixels(props.length orelse 181, 24));
    const travel = rail - 1;
    const limits = props.om.limits orelse true;
    const labels = props.om.labels orelse true;
    const vertical = props.orientation == .vertical;

    // One mark per value: where it sits, and its number if that shows.
    const marks = arena.alloc(Mark, values.len) catch return;
    var widest: f32 = least_number_width;
    for (marks, values) |*mark, value| {
        const place = contract.check("scale", range.toFraction(value, props.min, props.max, props.curve));
        const limit = value == props.min or value == props.max;
        const shown = if (limit) limits else labels;
        mark.* = .{
            .position = @intFromFloat(range.round(@as(f64, @floatFromInt(travel)) * place)),
            .text = if (shown) number.text(props.format, value) else "",
            .side = if (value == props.min) .start else if (value == props.max) .end else .middle,
        };
        widest = @max(widest, text.body.width(mark.text));
    }

    const numbers = limits or labels;
    const length: f32 = @floatFromInt(rail);
    const breadth: f32 = ticks_width + if (!numbers) 0 else gap + if (vertical) widest else @as(f32, line);
    var wd: dvui.WidgetData = .init(@src(), .{}, .{
        .name = "Scale ticks",
        .min_size_content = if (vertical) .{ .w = breadth, .h = length } else .{ .w = length, .h = breadth },
    });
    wd.register();
    const rs = wd.contentRectScale();
    const muted = theme.tone(.muted);
    var painter: pixels.Painter = .init(rs);
    if (vertical) painter.rect(4, 0, 2, rail, muted) else painter.rect(0, 4, rail, 2, muted);
    for (marks, 0..) |mark, i| {
        tick(&painter, mark.position, rail, 4, vertical);
        if (props.om.divisions and i > 0) {
            tick(&painter, division(marks[i - 1].position, mark.position, travel), rail, 2, vertical);
        }
    }
    painter.finish();

    const center: i32 = @intFromFloat(range.round(@as(f64, @floatFromInt(travel)) / 2));
    for (marks) |mark| {
        const width = text.body.width(mark.text);
        const position: f32 = @floatFromInt(mark.position);
        const x: f32, const y: f32 = if (vertical) .{
            ticks_width + gap,
            length - line - std.math.clamp(position - 6, 0, length - line),
        } else .{
            switch (mark.side) {
                .start => position,
                // Tracking hangs over the edge, so that the last digit lines up with the rail.
                .end => length + 1 - width,
                .middle => position + 0.5 - width / 2,
            },
            ticks_width + gap,
        };
        text.paint(rs, mark.text, x, y, .{
            .color = if (mark.position == center) theme.tone(.blue) else muted,
            .dy = 1,
        });
    }
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

const Mark = struct { position: i32, text: []const u8, side: enum { start, middle, end } };

fn tick(painter: *pixels.Painter, position: i32, rail: i32, length: i32, vertical: bool) void {
    const muted = theme.tone(.muted);
    if (vertical) {
        painter.rect(4 - length, rail - 1 - position, length, 1, muted);
    } else {
        painter.rect(position, 4 - length, 1, length, muted);
    }
}

/// Half-pixel divisions snap away from the center, to keep the scale symmetric.
fn division(a: i32, b: i32, travel: i32) i32 {
    const sum = a + b;
    return if (sum < travel) @divFloor(sum, 2) else -@divFloor(-sum, 2);
}

const Error = range.Error || error{OutOfMemory};

/// The given ticks that fit on the scale, in order and without repeats.
fn visible(arena: std.mem.Allocator, ticks: []const f64, min: f64, max: f64) Error![]const f64 {
    const sorted = try arena.dupe(f64, ticks);
    std.mem.sort(f64, sorted, {}, std.sort.asc(f64));
    var values: std.ArrayList(f64) = .empty;
    for (sorted) |value| {
        const repeated = values.items.len > 0 and values.items[values.items.len - 1] == value;
        if (value >= min and value <= max and !repeated) try values.append(arena, value);
    }
    return values.items;
}

fn automatic(arena: std.mem.Allocator, min: f64, max: f64, curve: types.Curve) Error![]const f64 {
    var values: std.ArrayList(f64) = .empty;
    if (curve == .linear) {
        for (0..5) |quarter| {
            const fraction = @as(f64, @floatFromInt(quarter)) / 4;
            try values.append(arena, try range.fromFraction(fraction, min, max, curve));
        }
        return values.items;
    }
    if (!(min > 0)) return error.InvalidCurve;
    try values.append(arena, min);
    var decade = std.math.pow(f64, 10, @ceil(@log10(min) - 1e-9));
    while (decade < max) : (decade *= 10) {
        // Leave room for the numbers at each end.
        const place = try range.toFraction(decade, min, max, curve);
        if (place > 0.12 and place < 0.88) try values.append(arena, range.precise(decade));
    }
    try values.append(arena, max);
    return values.items;
}

test "a linear scale marks quarters and a log scale marks decades" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualSlices(f64, &.{ 0, 25, 50, 75, 100 }, try automatic(arena.allocator(), 0, 100, .linear));
    try std.testing.expectEqualSlices(f64, &.{ 20, 100, 1000, 20_000 }, try automatic(arena.allocator(), 20, 20_000, .log));
    try std.testing.expectError(error.InvalidCurve, automatic(arena.allocator(), 0, 100, .log));
}

test "given ticks are sorted, unique and in range" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualSlices(f64, &.{ 0, 40, 100 }, try visible(arena.allocator(), &.{ 100, 40, 0, 40, 130 }, 0, 100));
}

test "divisions stay symmetric around the center" {
    try std.testing.expectEqual(22, division(0, 45, 180));
    try std.testing.expectEqual(158, division(135, 180, 180));
    try std.testing.expectEqual(45, division(0, 90, 180));
}

//! Levels across a range, such as the loudness of each frequency.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const contract = @import("../internal/contract.zig");
const frames = @import("../internal/frame.zig");
const layout = @import("../internal/layout.zig");
const part = @import("../internal/part.zig");
const range = @import("../internal/range.zig");
const scale = @import("scale.zig");
const Painter = @import("../internal/pixels.zig").Painter;

const Interval = types.Interval;

/// The strongest sample and where it sits in the range.
pub const Peak = struct { value: f64, at: f64 };

pub const Reading = struct {
    samples: []const f64,
    min: f64,
    max: f64,
    range: Interval,
    peak: ?Peak,
    band: ?Interval,
    cursor: ?f64,
};

pub const ScaleProps = types.Owned(scale.Props, &.{ "min", "max", "orientation", "curve" });

pub const Om = struct {
    /// Levels to hold above the bars, one per sample.
    peaks: ?[]const f64 = null,
    /// Graduations along the range.
    axis: types.Part(Reading, ScaleProps) = .off,
    /// Earlier spectra, newest first, falling away below the bars.
    waterfall: []const []const f64 = &.{},
};

pub const Props = struct {
    /// Levels, evenly spaced across the range.
    samples: []const f64,
    min: f64 = 0,
    max: f64 = 100,
    /// What the first and last samples stand for, such as frequencies. Null counts samples.
    range: ?Interval = null,
    curve: types.Curve = .linear,
    /// Part of the range to light. The rest dims.
    band: ?Interval = null,
    /// A hairline at one place in the range.
    cursor: ?f64 = null,
    /// Plot size in whole pixels. The waterfall adds two for each row.
    width: f64 = 165,
    height: f64 = 47,
    /// Color of the bars.
    tone: types.Tone = .pink,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const heat = [_]types.Tone{ .muted, .blue, .paper };
const row_height = 2;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const last: f64 = @floatFromInt(@max(1, props.samples.len -| 1));
    const span = props.range orelse Interval{ .start = 0, .end = last };
    contract.require("spectrum", std.math.isFinite(props.min) and std.math.isFinite(props.max) and
        props.min < props.max and span.start < span.end, "expected finite bounds with min < max and an increasing range");
    const width = contract.check("spectrum", range.pixels(props.width, 16));
    const height = contract.check("spectrum", range.pixels(props.height, 12));
    const reading: Reading = .{
        .samples = props.samples,
        .min = props.min,
        .max = props.max,
        .range = span,
        .peak = loudest(props.samples, span),
        .band = props.band,
        .cursor = props.cursor,
    };
    var frame: frames.Frame(Reading) = .init(src, "Spectrum", props.regions, reading, frames.outside(opts));
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = 4 }, .{
        .min_size_content = .{ .w = @floatFromInt(width) },
        .max_size_content = .width(@floatFromInt(width)),
    });
    defer stack.deinit();
    const columns: Columns = .of(props.samples.len, width, span, props.curve);
    drawPlot(@src(), props, columns, width, height, frames.inside(opts, summary(reading.peak)));
    if (part.resolve(props.om.axis, reading)) |shown| {
        var axis = types.complete(scale.Props, shown, .{
            .min = span.start,
            .max = span.end,
            .orientation = types.Orientation.horizontal,
            .curve = props.curve,
        });
        if (axis.length == null) axis.length = @floatFromInt(columns.drawn);
        scale.draw(@src(), axis, .{});
    }
}

/// How samples spread over columns of pixels.
const Columns = struct {
    samples: usize,
    count: u31,
    /// Width of a column, including its gap of one.
    pitch: u31,
    /// Width without the gap after the last column.
    drawn: u31,
    range: Interval,
    curve: types.Curve,

    fn of(samples: usize, width: u31, span: Interval, curve: types.Curve) Columns {
        const pitch: u31 = @intCast(@max(2, width / @max(1, samples)));
        const count = width / pitch;
        return .{
            .samples = samples,
            .count = count,
            .pitch = pitch,
            .drawn = count * pitch - 1,
            .range = span,
            .curve = curve,
        };
    }

    fn pixel(columns: Columns, at: f64) i32 {
        const place = contract.check("spectrum", range.toFraction(at, columns.range.start, columns.range.end, columns.curve));
        // A log curve sends what is below zero nowhere.
        const inside = if (std.math.isNan(place)) 0 else std.math.clamp(place, 0, 1);
        return @intFromFloat(range.round(inside * @as(f64, @floatFromInt(columns.drawn - 1))));
    }

    /// The samples nearest a column. Narrow plots keep the loudest of several.
    fn bin(columns: Columns, column: usize) [2]usize {
        const even = columns.samples == columns.count;
        const first = if (even and columns.count > 1) column else columns.sample(column);
        const end = if (even) column + 1 else columns.sample(column + 1);
        return .{ first, @max(first + 1, end) };
    }

    fn sample(columns: Columns, column: usize) usize {
        const span = columns.range;
        const place = @as(f64, @floatFromInt(column)) / @as(f64, @floatFromInt(columns.count));
        const at = contract.check("spectrum", range.fromFraction(place, span.start, span.end, columns.curve));
        const last: f64 = @floatFromInt(columns.samples -| 1);
        return @intFromFloat(@max(0, range.round((at - span.start) / (span.end - span.start) * last)));
    }

    /// The level of a column, from 0 to 1.
    fn level(columns: Columns, source: []const f64, column: usize, min: f64, max: f64) f64 {
        const from, const to = columns.bin(column);
        var most: f64 = 0;
        for (source[@min(from, source.len)..@min(to, source.len)]) |value| {
            if (std.math.isFinite(value)) most = @max(most, (value - min) / (max - min));
        }
        return @min(1, most);
    }
};

fn drawPlot(src: std.lang.SourceLocation, props: Props, columns: Columns, width: u31, height: u31, opts: dvui.Options) void {
    const fall = props.om.waterfall;
    const falling: usize = if (fall.len > 0) 2 + fall.len * row_height else 0;
    const deep = height + falling;
    const defaults: dvui.Options = .{
        .name = "Spectrum plot",
        .role = .image,
        .min_size_content = .{ .w = @floatFromInt(width), .h = @floatFromInt(deep) },
    };
    var wd: dvui.WidgetData = .init(src, .{}, defaults.override(opts));
    wd.register();
    const tokens = theme.current();
    var painter: Painter = .init(wd.contentRectScale());
    const lit: ?[2]i32 = if (props.band) |band| .{ columns.pixel(band.start), columns.pixel(band.end) } else null;
    if (lit) |ends| painter.rect(ends[0], 0, ends[1] - ends[0] + 1, height, tokens.panel);
    painter.rect(0, height - 1, columns.drawn, 1, tokens.line);

    const pitch: i32 = columns.pitch;
    for (0..columns.count) |column| {
        const x = @as(i32, @intCast(column)) * pitch;
        const top = topOf(columns.level(props.samples, column, props.min, props.max), height);
        const inside = if (lit) |ends| x + pitch - 1 > ends[0] and x <= ends[1] else true;
        painter.rect(x, top, pitch - 1, height - top, if (inside) tokens.tone(props.tone) else tokens.muted);
    }
    if (props.om.peaks) |peaks| for (0..columns.count) |column| {
        const x = @as(i32, @intCast(column)) * pitch;
        const top = topOf(columns.level(peaks, column, props.min, props.max), height);
        painter.rect(x, @max(0, top - 2), pitch - 1, 1, tokens.paper);
    };
    for (fall, 0..) |row, i| {
        // One pixel of ink between rows gives the trace its scan lines.
        const y = height + 2 + i * row_height;
        var from: usize = 0;
        while (from < columns.count) {
            const shade = warmth(columns.level(row, from, props.min, props.max));
            var to = from + 1;
            while (to < columns.count and warmth(columns.level(row, to, props.min, props.max)) == shade) to += 1;
            if (shade > 0) painter.rect(from * columns.pitch, y, (to - from) * columns.pitch - 1, 1, tokens.tone(heat[shade - 1]));
            from = to;
        }
    }
    if (props.cursor) |cursor| if (cursor >= columns.range.start and cursor <= columns.range.end) {
        painter.rect(columns.pixel(cursor), 0, 1, deep, tokens.green);
    };
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

fn topOf(level: f64, height: i32) i32 {
    const reach: i32 = @intFromFloat(range.round(level * @as(f64, @floatFromInt(height - 2))));
    return height - @max(1, reach);
}

/// The shade of a level in the waterfall, where 0 is none.
fn warmth(level: f64) usize {
    const steps: f64 = heat.len;
    return @intFromFloat(@min(steps, @floor(level * (steps + 1.4))));
}

fn loudest(samples: []const f64, span: Interval) ?Peak {
    var best: ?usize = null;
    for (samples, 0..) |sample, i| {
        if (std.math.isFinite(sample) and (best == null or sample > samples[best.?])) best = i;
    }
    const index: f64 = @floatFromInt(best orelse return null);
    const last: f64 = @floatFromInt(@max(1, samples.len - 1));
    return .{ .value = samples[best.?], .at = span.start + (span.end - span.start) * index / last };
}

fn summary(peak: ?Peak) []const u8 {
    const found = peak orelse return "Spectrum, no samples";
    return dvui.currentWindow().arena().print("Spectrum, peak {d} at {d}", .{ short(found.value), short(found.at) }) catch "Spectrum";
}

/// Two decimals at most.
fn short(value: f64) f64 {
    return range.round(value * 100) / 100;
}

test "narrow plots keep the loudest of several samples" {
    const samples = [_]f64{ 0, 0, 90, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 20 };
    const columns: Columns = .of(samples.len, 16, .{ .start = 0, .end = 19 }, .linear);
    try std.testing.expectEqual(8, columns.count);
    try std.testing.expectEqual(15, columns.drawn);
    try std.testing.expectEqual(0.9, columns.level(&samples, 1, 0, 100));
    try std.testing.expectEqual(0, columns.level(&samples, 3, 0, 100));
}

test "as many columns as samples match one to one" {
    const samples = [_]f64{ 1, 40, 3 };
    const columns: Columns = .of(samples.len, 30, .{ .start = 20, .end = 20_000 }, .log);
    try std.testing.expectEqual(10, columns.pitch);
    try std.testing.expectEqual(0.4, columns.level(&samples, 1, 0, 100));
    try std.testing.expectEqual(0, columns.pixel(-5));
    try std.testing.expectEqual(28, columns.pixel(90_000));
}

test "the peak knows its place in the range" {
    const samples = [_]f64{ 10, std.math.nan(f64), 90, 20, 5 };
    try std.testing.expectEqual(Peak{ .value = 90, .at = 300 }, loudest(&samples, .{ .start = 100, .end = 500 }).?);
    try std.testing.expectEqual(null, loudest(&.{}, .{ .start = 0, .end = 1 }));
}

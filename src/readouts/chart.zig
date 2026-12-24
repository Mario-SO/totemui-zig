//! Several series over one pair of axes, with a cursor to read them by.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../kit/control.zig");
const frames = @import("../internal/frame.zig");
const identity = @import("../internal/identity.zig");
const keys = @import("../internal/keys.zig");
const label = @import("label.zig");
const layout = @import("../kit/layout.zig");
const number = @import("../internal/number.zig");
const part = @import("../internal/part.zig");
const range = @import("../internal/range.zig");
const scale = @import("scale.zig");
const trace = @import("../internal/trace.zig");
const value = @import("value.zig");
const Painter = @import("../kit/pixels.zig").Painter;

pub const Plot = enum { line, stepped, filled };

pub const Series = struct {
    id: []const u8,
    label: []const u8,
    samples: []const f64,
    /// Null takes the next one of blue, green, pink, red and paper.
    tone: ?types.Tone = null,
};

pub const Reading = struct {
    series: []const Series,
    min: f64,
    max: f64,
    range: types.Interval,
    /// The sample under the cursor, or the last one.
    index: usize,
};

pub const Cursor = union(enum) {
    off,
    /// Index of the sample to read.
    at: usize,
    /// People move this one by pointer or arrow keys. Share it to link charts.
    live: *?usize,
};

pub const ScaleProps = types.Owned(scale.Props, &.{ "min", "max", "orientation", "length" });

pub const Om = struct {
    /// Names and values, at the cursor if there is one.
    legend: bool = true,
    scale: types.Part(Reading, ScaleProps) = .off,
    axis: types.Part(Reading, ScaleProps) = .off,
    grid: bool = true,
    /// A level to stay under.
    threshold: ?f64 = null,
};

pub const Props = struct {
    label: []const u8,
    /// Evenly spaced samples that share both axes.
    series: []const Series,
    plot: Plot = .line,
    min: f64 = 0,
    max: f64 = 100,
    /// What the first and last samples stand for. Null counts samples.
    range: ?types.Interval = null,
    cursor: Cursor = .off,
    format: ?number.Format = null,
    /// Plot size in whole pixels.
    width: f64 = 320,
    height: f64 = 120,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},

    fn count(props: Props) usize {
        var most: usize = 1;
        for (props.series) |series| most = @max(most, series.samples.len);
        return most;
    }

    /// The sample under the cursor.
    fn at(props: Props) ?usize {
        const index = switch (props.cursor) {
            .off => return null,
            .at => |index| index,
            .live => |index| index.* orelse return null,
        };
        return @min(index, props.count() - 1);
    }

    fn read(props: Props) Reading {
        const last: f64 = @floatFromInt(@max(1, props.count() - 1));
        return .{
            .series = props.series,
            .min = props.min,
            .max = props.max,
            .range = props.range orelse .{ .start = 0, .end = last },
            .index = props.at() orelse props.count() - 1,
        };
    }

    fn tone(props: Props, index: usize) types.Tone {
        return props.series[index].tone orelse tones[index % tones.len];
    }

    /// What a series says at the cursor. NaN is no data.
    fn level(props: Props, series: Series) f64 {
        if (props.at()) |index| {
            return if (index < series.samples.len) series.samples[index] else std.math.nan(f64);
        }
        // The newest sample that has a value, so a series still filling in shows where it got to.
        var i = series.samples.len;
        while (i > 0) {
            i -= 1;
            if (std.math.isFinite(series.samples[i])) return series.samples[i];
        }
        return std.math.nan(f64);
    }

    fn words(props: Props, amount: f64, missing: []const u8) []const u8 {
        return if (std.math.isFinite(amount)) number.text(props.format, amount) else missing;
    }

    /// Every series at the cursor: "IN 57, OUT no data".
    fn spoken(props: Props) []const u8 {
        var out: std.Io.Writer.Allocating = .init(dvui.currentWindow().arena());
        for (props.series, 0..) |series, i| {
            out.writer.print("{s}{s} {s}", .{
                if (i > 0) ", " else "", series.label, props.words(props.level(series), "no data"),
            }) catch return props.label;
        }
        return out.written();
    }
};

const tones = [_]types.Tone{ .blue, .green, .pink, .red, .paper };

/// Pixels of a sample and of a level.
const Place = struct {
    width: i32,
    height: i32,
    spacing: f64,
    min: f64,
    max: f64,

    fn of(props: Props, width: u31, height: u31) Place {
        const gaps: f64 = @floatFromInt(@max(1, props.count() - 1));
        return .{
            .width = width,
            .height = height,
            .spacing = @as(f64, @floatFromInt(width - 3)) / gaps,
            .min = props.min,
            .max = props.max,
        };
    }

    fn column(place: Place, index: usize) i32 {
        return 1 + @as(i32, @intFromFloat(range.round(@as(f64, @floatFromInt(index)) * place.spacing)));
    }

    fn row(place: Place, amount: f64) i32 {
        const fraction = std.math.clamp((amount - place.min) / (place.max - place.min), 0, 1);
        const floor: f64 = @floatFromInt(place.height - 4);
        return @intFromFloat(range.round(floor - fraction * @as(f64, @floatFromInt(place.height - 7))));
    }

    fn sample(place: Place, x: f32, count: usize) usize {
        const last: f64 = @floatFromInt(count - 1);
        return @intFromFloat(std.math.clamp(range.round((x - 1) / place.spacing), 0, last));
    }
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const width = contract.check("chart", range.pixels(props.width, 32));
    const height = contract.check("chart", range.pixels(props.height, 24));
    var frame: frames.Frame(Reading) = .init(src, "Chart", props.regions, props.read(), frames.outside(opts));
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = 4 }, .{});
    defer stack.deinit();
    if (props.om.legend) drawLegend(@src(), props);

    const body = layout.row(@src(), .{}, .{});
    defer body.deinit();
    if (props.om.scale != .off) {
        const block = layout.row(@src(), .{}, .{ .padding = .{ .y = 3, .h = 3 } });
        defer block.deinit();
        if (part.resolve(props.om.scale, props.read())) |shown| {
            var levels = types.complete(scale.Props, shown, .{
                .min = props.min,
                .max = props.max,
                .orientation = types.Orientation.vertical,
                .length = @as(?f64, height - 6),
            });
            if (levels.format == null) levels.format = props.format;
            scale.draw(@src(), levels, .{});
        }
    }
    const plot = layout.column(@src(), .{ .gap = 4 }, .{ .margin = .{ .x = 6 } });
    defer plot.deinit();
    drawPlot(@src(), props, .of(props, width, height), frames.inside(opts, props.label));
    frame.reading = props.read();
    if (props.om.axis != .off) {
        const block = layout.row(@src(), .{}, .{ .padding = .{ .x = 1 } });
        defer block.deinit();
        if (part.resolve(props.om.axis, frame.reading)) |shown| scale.draw(@src(), types.complete(scale.Props, shown, .{
            .min = frame.reading.range.start,
            .max = frame.reading.range.end,
            .orientation = types.Orientation.horizontal,
            .length = @as(?f64, width - 2),
        }), .{});
    }
}

fn drawLegend(src: std.lang.SourceLocation, props: Props) void {
    const legend = layout.row(src, .{ .gap = 14 }, .{});
    defer legend.deinit();
    for (props.series, 0..) |series, i| {
        const item = layout.row(@src(), .{ .gap = 5, .cross = .center }, .{ .id_extra = identity.extra(series.id) });
        defer item.deinit();
        var swatch: dvui.WidgetData = .init(@src(), .{}, .{ .name = "Swatch", .min_size_content = .{ .w = 7, .h = 3 } });
        swatch.register();
        var painter: Painter = .init(swatch.contentRectScale());
        painter.rect(0, 0, 7, 3, theme.tone(props.tone(i)));
        painter.finish();
        swatch.minSizeSetAndRefresh();
        swatch.minSizeReportToParent();
        label.draw(@src(), .{ .text = series.label, .tone = .muted }, .{});
        value.draw(@src(), .{
            .value = .{ .text = props.words(props.level(series), "--") },
            .treatment = .plain,
        }, .{});
    }
}

fn drawPlot(src: std.lang.SourceLocation, props: Props, place: Place, opts: dvui.Options) void {
    const size: dvui.Size = .{ .w = @floatFromInt(place.width), .h = @floatFromInt(place.height) };
    if (props.cursor != .live) {
        const arena = dvui.currentWindow().arena();
        const words = arena.print("{s}: {s}", .{ opts.label.?.text, props.spoken() }) catch props.label;
        const defaults: dvui.Options = .{ .role = .image, .min_size_content = size };
        var named = defaults.override(opts);
        named.label = .{ .text = words };
        var wd: dvui.WidgetData = .init(src, .{}, named);
        wd.register();
        paint(wd.contentRectScale(), props, place, false);
        wd.minSizeSetAndRefresh();
        wd.minSizeReportToParent();
        return;
    }

    const slider: dvui.Options = .{ .role = .slider };
    var control: controls.Control = undefined;
    control.init(src, .{ .size = size, .keys = .{ .travel = true }, .cursor = .crosshair }, slider.override(opts));
    defer control.deinit();
    const before = props.at();
    follow(&control, props, place);
    // The legend above already shows the last sample. Draw it again.
    if (props.at() != before) dvui.refresh(null, @src(), control.wd.id);
    access.range(&control.wd, .{
        .value = @floatFromInt(props.read().index),
        .min = 0,
        .max = @floatFromInt(props.count() - 1),
        .step = 1,
        .editable = true,
    });
    access.valueText(&control.wd, props.spoken());
    paint(control.wd.contentRectScale(), props, place, control.ring());
}

fn follow(control: *controls.Control, props: Props, place: Place) void {
    const cursor = props.cursor.live;
    const count = props.count();
    while (control.next()) |input| switch (input) {
        .press => |pointer| cursor.* = place.sample(pointer.x, count),
        .key => |key| {
            if (key.code == .escape) {
                if (cursor.* == null) continue;
                control.consume();
                cursor.* = null;
                continue;
            }
            if (!keys.plain(key)) continue;
            const index = props.at() orelse count - 1;
            cursor.* = switch (key.code) {
                .left => index -| 1,
                .right => @min(index + 1, count - 1),
                .page_down => index -| 10,
                .page_up => @min(index + 10, count - 1),
                .home => 0,
                .end => count - 1,
                else => continue,
            };
            control.consume();
        },
        .text => |string| {
            const typed = std.fmt.parseFloat(f64, string) catch continue;
            if (!std.math.isFinite(typed)) continue;
            cursor.* = @intFromFloat(std.math.clamp(range.round(typed), 0, @as(f64, @floatFromInt(count - 1))));
        },
        else => {},
    };

    // The cursor follows the pointer when it moves, so that the keys can take it from there.
    const last = dvui.dataGetPtrDefault(null, control.wd.id, "_pointer", ?dvui.Point.Physical, null);
    if (control.hovered) {
        const pointer = dvui.currentWindow().mouse_pt;
        if (!std.meta.eql(last.*, @as(?dvui.Point.Physical, pointer))) {
            cursor.* = place.sample(control.wd.contentRectScale().pointFromPhysical(pointer).x, count);
        }
        last.* = pointer;
    } else if (last.* != null) {
        last.* = null;
        cursor.* = null;
    }
}

fn paint(rs: dvui.RectScale, props: Props, place: Place, ring: bool) void {
    const arena = dvui.currentWindow().arena();
    const tokens = theme.current();
    const width = place.width;
    const height = place.height;
    var painter: Painter = .init(rs);
    defer painter.finish();
    if (ring) painter.border(-1, -1, width + 2, height + 2, 1, tokens.blue);
    if (props.om.grid) for (0..5) |quarter| {
        const amount = props.min + @as(f64, @floatFromInt(quarter)) / 4 * (props.max - props.min);
        painter.dots(1, place.row(amount), width - 2, 4, tokens.line);
    };

    const traces = arena.alloc(trace.Trace, props.series.len) catch return;
    for (traces, props.series) |*line, series| line.* = contract.check("chart", trace.project(arena, series.samples, switch (props.plot) {
        .line => .line,
        .stepped => .stepped,
        .filled => .filled,
    }, .{ .min = props.min, .max = props.max, .width = @intCast(width), .height = @intCast(height) }));

    if (props.plot == .filled) for (traces, 0..) |line, i| {
        const dither = tokens.tone(props.tone(i)).opacity(0.4);
        for (line.columns, 0..) |column, at| {
            if (column.empty()) continue;
            const x: i32 = @intCast(at);
            var y = column.fill + @mod(column.fill + x, 2);
            while (y < height - 1) : (y += 2) painter.rect(x, y, 1, 1, dither);
        }
    };
    if (props.om.threshold) |threshold| {
        const y = place.row(threshold);
        var x: i32 = 1;
        while (x < width - 1) : (x += 6) painter.rect(x, y, @min(4, width - 1 - x), 1, tokens.red);
    }
    // The first series goes on top.
    var i = traces.len;
    while (i > 0) {
        i -= 1;
        const color = tokens.tone(props.tone(i));
        for (traces[i].columns, 0..) |column, x| {
            if (!column.empty()) painter.rect(x, column.top, 1, column.end - column.top, color);
        }
    }
    const x = place.column(props.at() orelse return);
    painter.rect(x, 0, 1, height, tokens.paper);
    for (props.series, 0..) |series, at| {
        const amount = props.level(series);
        if (!std.math.isFinite(amount)) continue;
        const y = place.row(amount);
        painter.rect(x - 2, y - 2, 5, 5, tokens.ink);
        painter.border(x - 2, y - 2, 5, 5, 1, tokens.tone(props.tone(at)));
    }
}

test "the pointer and the pixels agree on a sample" {
    const samples = [_]f64{ 100, 50, 0 };
    const props: Props = .{ .label = "Load", .series = &.{.{ .id = "x", .label = "X", .samples = &samples }} };
    const place: Place = .of(props, 103, 57);
    for (0..samples.len) |i| {
        try std.testing.expectEqual(i, place.sample(@floatFromInt(place.column(i)), samples.len));
    }
    try std.testing.expectEqual(3, place.row(100));
    try std.testing.expectEqual(53, place.row(-20));
    try std.testing.expectEqual(2, place.sample(5000, samples.len));
}

test "a series still filling in shows where it got to" {
    const nan = std.math.nan(f64);
    const series: Series = .{ .id = "y", .label = "Y", .samples = &.{ 0, 7, nan } };
    var index: ?usize = null;
    const props: Props = .{ .label = "Load", .series = &.{series}, .cursor = .{ .live = &index } };
    try std.testing.expectEqual(7, props.level(series));
    index = 2;
    try std.testing.expect(std.math.isNan(props.level(series)));
    index = 90;
    try std.testing.expectEqual(2, props.at());
}

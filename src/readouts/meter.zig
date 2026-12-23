//! A level between two bounds, with a peak and a threshold.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const art = @import("../internal/art.zig");
const contract = @import("../internal/contract.zig");
const frames = @import("../internal/frame.zig");
const layout = @import("../internal/layout.zig");
const part = @import("../internal/part.zig");
const range = @import("../internal/range.zig");
const scale = @import("scale.zig");
const Painter = @import("../internal/pixels.zig").Painter;

pub const Fill = enum { continuous, segmented };

pub const Reading = struct {
    min: f64,
    max: f64,
    value: f64,
    /// Where the value sits, from 0 to 1.
    fraction: f64,
    orientation: types.Orientation,
    fill: Fill,
};

pub const ScaleProps = types.Owned(scale.Props, &.{ "min", "max", "orientation" });

pub const Om = struct {
    peak: ?f64 = null,
    threshold: ?f64 = null,
    /// Null shows the standard scale, unless a parent component has a better default.
    scale: ?types.Part(Reading, ScaleProps) = null,
};

pub const Props = struct {
    value: f64,
    min: f64 = 0,
    max: f64 = 100,
    orientation: types.Orientation = .horizontal,
    fill: Fill = .continuous,
    /// Travel in whole pixels. Null is 181, or the length of the control that owns the meter.
    length: ?f64 = null,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const thickness = 10;
const peak_height = 6;
const gap = 2;
const segment = 8;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    contract.require("meter", std.math.isFinite(props.value) and std.math.isFinite(props.max - props.min) and
        props.min < props.max, "expected a finite value and finite bounds with min < max");
    const vertical = props.orientation == .vertical;
    const reading: Reading = .{
        .min = props.min,
        .max = props.max,
        .value = props.value,
        .fraction = fractionOf(props, props.value),
        .orientation = props.orientation,
        .fill = props.fill,
    };
    var frame: frames.Frame(Reading) = .init(src, "Meter", props.regions, reading, frames.outside(opts));
    defer frame.deinit();
    const rail: i32 = contract.check("meter", range.pixels(props.length orelse 181, 24));

    const stack = if (vertical)
        layout.row(@src(), .{ .gap = gap, .cross = .center }, .{})
    else
        layout.column(@src(), .{ .gap = gap, .cross = .center }, .{});
    defer stack.deinit();
    drawRail(@src(), props, reading, rail, frames.inside(opts, "Level"));

    if (part.resolve(props.om.scale orelse .on, reading)) |partial| {
        var scaled = types.complete(scale.Props, partial, .{
            .min = props.min,
            .max = props.max,
            .orientation = props.orientation,
        });
        if (scaled.length == null) scaled.length = @floatFromInt(rail);
        if (scaled.om.labels == null) scaled.om.labels = false;
        scale.draw(@src(), scaled, .{});
    }
}

fn drawRail(src: std.lang.SourceLocation, props: Props, reading: Reading, rail: i32, opts: dvui.Options) void {
    const vertical = props.orientation == .vertical;
    // The peak's gutter, when there is one, sits before the rail.
    const gutter: i32 = if (props.om.peak != null) peak_height + gap else 0;
    const size: dvui.Size = if (vertical)
        .{ .w = @floatFromInt(gutter + thickness), .h = @floatFromInt(rail) }
    else
        .{ .w = @floatFromInt(rail), .h = @floatFromInt(gutter + thickness) };
    const defaults: dvui.Options = .{ .name = "Meter rail", .role = .meter, .min_size_content = size };
    var wd: dvui.WidgetData = .init(src, .{}, defaults.override(opts));
    wd.register();
    access.range(&wd, .{ .value = props.value, .min = props.min, .max = props.max, .orientation = props.orientation });

    var painter: Painter = .init(wd.contentRectScale());
    const level: i32 = whole(@as(f64, @floatFromInt(rail)) * reading.fraction);
    // Segments are 8px with a 1px gap. The dither keeps its phase across them.
    const run: i32 = if (props.fill == .segmented) segment else rail;
    var start: i32 = 0;
    while (start < rail) : (start += run + 1) {
        const length = @min(run, rail - start);
        const lit = std.math.clamp(level - start, 0, length);
        if (vertical) {
            painter.rect(gutter, rail - start - length, thickness, length, theme.current().line);
            painter.checker(gutter, 0, gutter, rail - start - lit, thickness, lit, theme.tone(.blue));
        } else {
            painter.rect(start, gutter, length, thickness, theme.current().line);
            painter.checker(0, gutter, start, gutter, lit, thickness, theme.tone(.blue));
        }
    }
    if (props.om.threshold) |threshold| {
        const position = @min(rail - 2, along(props, rail, threshold));
        if (vertical) {
            painter.rect(gutter, rail - 2 - position, thickness, 2, theme.tone(.red));
        } else {
            painter.rect(position, gutter, 2, thickness, theme.tone(.red));
        }
    }
    if (props.om.peak) |peak| {
        const position = along(props, rail, peak);
        const picture = art.marker_peak;
        const color = theme.tone(.green);
        if (vertical) {
            painter.artTurned(picture, 0, std.math.clamp(rail - 4 - position, 2, rail - 8) - 2, .quarter, color);
        } else {
            painter.artTurned(picture, std.math.clamp(position - 5, 0, rail - 10), 0, .half, color);
        }
    }
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

/// The pixel of a value on the rail. Both ends have one.
fn along(props: Props, rail: i32, value: f64) i32 {
    return whole(@as(f64, @floatFromInt(rail - 1)) * fractionOf(props, value));
}

fn fractionOf(props: Props, value: f64) f64 {
    return std.math.clamp((value - props.min) / (props.max - props.min), 0, 1);
}

fn whole(value: f64) i32 {
    return @intFromFloat(range.round(value));
}

test "levels stay on the rail" {
    try std.testing.expectEqual(0.7, fractionOf(.{ .value = 70 }, 70));
    try std.testing.expectEqual(1, fractionOf(.{ .value = 0 }, 400));
    try std.testing.expectEqual(180, along(.{ .value = 0 }, 181, 100));
}

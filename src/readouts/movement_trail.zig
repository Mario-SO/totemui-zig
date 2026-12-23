//! Where a point has been, from its oldest sample to its latest.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const anchor = @import("../internal/anchor.zig");
const contract = @import("../internal/contract.zig");
const grid = @import("grid.zig");
const layout = @import("../internal/layout.zig");
const marker = @import("marker.zig");
const part = @import("../internal/part.zig");
const position = @import("../internal/position.zig");
const range = @import("../internal/range.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

const AxisRange = types.AxisRange;
const Point = types.Point;

pub const Path = enum { fading, solid };

pub const Reading = struct {
    points: []const Point,
    path: Path,
    x_range: AxisRange,
    y_range: AxisRange,
    previous: ?Point,
    latest: ?Point,
};

pub const Backdrop = types.Owned(grid.Props, &.{ "display", "point", "previous", "trail", "x_range", "y_range", "size" });
pub const MarkerProps = types.Owned(marker.Props, &.{"shape"});

pub const Om = struct {
    /// A grid behind the trail, on the same axes.
    grid: types.Part(Reading, Backdrop) = .off,
    /// A dot on every sample. Null shows them, unless a parent component has a better default.
    points: ?bool = null,
    /// The mark on the sample before the latest one.
    previous: types.Part(Reading, MarkerProps) = .on,
};

pub const Props = struct {
    /// From the oldest to the latest.
    points: []const Point,
    path: Path = .fading,
    x_range: AxisRange = position.pad_range,
    y_range: AxisRange = position.pad_range,
    /// Side of the square plot in whole pixels.
    size: f64 = position.plot_size,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const arena = dvui.currentWindow().arena();
    const side = contract.check("movementTrail", range.pixels(props.size, 32));
    const count = props.points.len;
    const reading: Reading = .{
        .points = props.points,
        .path = props.path,
        .x_range = props.x_range,
        .y_range = props.y_range,
        .previous = if (count > 1) props.points[count - 2] else null,
        .latest = if (count > 0) props.points[count - 1] else null,
    };
    var frame: Frame(Reading) = .init(src, "MovementTrail", props.regions, reading, opts);
    defer frame.deinit();

    const length: f32 = @floatFromInt(side);
    const plot = layout.row(@src(), .{}, .{
        .min_size_content = .all(length),
        .max_size_content = .{ .w = length, .h = length },
    });
    defer plot.deinit();
    const rs = plot.wd.contentRectScale();
    var painter: Painter = .init(rs);
    const clip = dvui.clip(painter.physical(0, 0, length, length));
    defer dvui.clipSet(clip);

    if (part.resolve(props.om.grid, reading)) |shown| {
        var backdrop = types.complete(grid.Props, shown, .{
            .display = grid.Display.grid,
            .point = null,
            .previous = null,
            .trail = null,
            .x_range = props.x_range,
            .y_range = props.y_range,
            .size = props.size,
        });
        backdrop.om.center = backdrop.om.center orelse false;
        grid.draw(@src(), backdrop, .{ .rect = .all(0) });
    }
    const pixels = arena.alloc(position.Pixel, count) catch return;
    for (pixels, props.points) |*pixel, point| {
        pixel.* = contract.check("movementTrail", position.project(point, props.x_range, props.y_range, side));
    }
    drawTrace(@src(), props, pixels, .{
        .rect = .{ .w = length, .h = length },
        .label = .{ .text = describe(arena, reading) },
    });
    if (count > 1 and props.om.previous != .off) {
        const at = anchored(@src(), pixels[count - 2]);
        defer at.deinit();
        if (part.resolve(props.om.previous, reading)) |shown| {
            marker.draw(@src(), types.complete(marker.Props, shown, .{ .shape = .outline }), .{});
        }
    }
    if (count > 0) {
        const at = anchored(@src(), pixels[count - 1]);
        defer at.deinit();
        marker.draw(@src(), .{ .shape = .square }, .{});
    }
}

fn anchored(src: std.lang.SourceLocation, pixel: position.Pixel) *layout.Flex {
    return anchor.centered(src, @floatFromInt(pixel.x), @floatFromInt(pixel.y), .{});
}

fn drawTrace(src: std.lang.SourceLocation, props: Props, pixels: []const position.Pixel, opts: dvui.Options) void {
    const defaults: dvui.Options = .{ .name = "Trace", .role = .image };
    var wd: dvui.WidgetData = .init(src, .{}, defaults.override(opts));
    wd.register();
    var painter: Painter = .init(wd.contentRectScale());
    const color = theme.tone(if (props.path == .solid) .blue else .green);
    const segments = pixels.len -| 1;
    for (0..segments) |i| {
        const age = fraction(props.path, i, segments);
        const faded = if (age < 1) color.opacity(opacity(age)) else color;
        var dots: position.PathIterator = .{ .points = pixels[i..][0..2] };
        while (dots.next()) |dot| painter.rect(dot.x, dot.y, 1, 1, faded);
    }
    if (props.om.points orelse true) for (pixels[0..segments], 0..) |pixel, i| {
        const age = fraction(props.path, i, segments);
        const paper = theme.tone(.paper);
        painter.rect(pixel.x - 1, pixel.y - 1, 3, 3, if (age < 1) paper.opacity(0.2 + 0.8 * age) else paper);
    };
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

/// How recent a segment is, up to 1 for the last one. Nothing fades on a solid path.
fn fraction(path: Path, index: usize, segments: usize) f32 {
    if (path == .solid or segments == 1) return 1;
    return @as(f32, @floatFromInt(index)) / @as(f32, @floatFromInt(segments - 1));
}

/// Opacities drawn by hand. They fall faster than the age of the samples.
const ramp = [_]f32{
    0.16, 0.19, 0.23, 0.27, 0.32, 0.36, 0.41, 0.46, 0.52, 0.57, 0.63, 0.69, 0.75, 0.81, 0.87, 0.93, 1,
};

fn opacity(age: f32) f32 {
    const place = age * (ramp.len - 1);
    const index: usize = @intFromFloat(@floor(place));
    const next: usize = @intFromFloat(@ceil(place));
    return ramp[index] + (ramp[next] - ramp[index]) * (place - @floor(place));
}

fn describe(arena: std.mem.Allocator, reading: Reading) []const u8 {
    const latest = reading.latest orelse return "Movement trail, no samples";
    return arena.print("Movement trail, {d} samples, latest X {d}, Y {d}", .{
        reading.points.len, latest.x, latest.y,
    }) catch "Movement trail";
}

test "a trail fades with age" {
    try std.testing.expectEqual(1, fraction(.solid, 0, 9));
    try std.testing.expectEqual(1, fraction(.fading, 0, 1));
    try std.testing.expectEqual(0, fraction(.fading, 0, 9));
    try std.testing.expectEqual(1, fraction(.fading, 8, 9));
    try std.testing.expectEqual(0.16, opacity(0));
    try std.testing.expectEqual(1, opacity(1));
    try std.testing.expectApproxEqAbs(0.175, opacity(0.5 / 16.0), 1e-6);
}

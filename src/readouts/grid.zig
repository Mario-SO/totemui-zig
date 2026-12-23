//! A plane with a point on it, as a plot, as coordinates or as both.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const contract = @import("../internal/contract.zig");
const label = @import("label.zig");
const layout = @import("../internal/layout.zig");
const marker = @import("marker.zig");
const position = @import("../internal/position.zig");
const range = @import("../internal/range.zig");
const ring = @import("../internal/ring.zig");
const text = @import("../internal/text.zig");
const value = @import("value.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

const AxisRange = types.AxisRange;
const Point = types.Point;

pub const System = enum { cartesian, polar };
pub const Display = enum { grid, coordinates, both };

/// Names of the four quarters of the plot.
pub const Quadrants = struct {
    upper_left: []const u8 = "02",
    upper_right: []const u8 = "01",
    lower_left: []const u8 = "03",
    lower_right: []const u8 = "04",
};

pub const Reading = struct {
    display: Display,
    system: System,
    x_range: AxisRange,
    y_range: AxisRange,
    point: ?Point,
    previous: ?Point,
    trail: ?[]const Point,
    /// Distance of the point from the origin, and its direction in degrees.
    radius: ?f64,
    angle: ?f64,
    /// Distance from the previous point.
    travel: ?f64,
};

pub const Om = struct {
    axes: bool = true,
    /// A plus on the center. Null shows it, unless a parent component has a better default.
    center: ?bool = null,
    divisions: bool = true,
    quadrants: ?Quadrants = null,
    point: bool = false,
    previous: bool = false,
    distance: enum { off, radius, travel } = .off,
    /// Null shows a trail that you supply. True also draws the way from `previous` to `point`.
    trail: ?bool = null,
    /// The name of the system, next to a plot with coordinates.
    system: bool = false,
};

pub const Props = struct {
    display: Display = .grid,
    system: System = .cartesian,
    x_range: AxisRange = .{ .min = -16, .max = 16 },
    y_range: AxisRange = .{ .min = -16, .max = 16 },
    /// Coordinates need a point. Without one they stay away.
    point: ?Point = null,
    previous: ?Point = null,
    trail: ?[]const Point = null,
    /// Side of the square plot in whole pixels.
    size: f64 = position.plot_size,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const side = contract.check("grid", range.pixels(props.size, 32));
    const reading = read(props);
    var frame: Frame(Reading) = .init(src, "Grid", props.regions, reading, opts);
    defer frame.deinit();

    const row = layout.row(@src(), .{ .gap = 20 }, .{});
    defer row.deinit();
    if (props.display != .coordinates) drawPlot(@src(), props, side);
    const point = props.point orelse return;
    if (props.display != .grid) drawReadings(@src(), props, reading, point, side);
}

fn read(props: Props) Reading {
    const polar: ?Polar = if (props.point) |point| .of(point) else null;
    return .{
        .display = props.display,
        .system = props.system,
        .x_range = props.x_range,
        .y_range = props.y_range,
        .point = props.point,
        .previous = props.previous,
        .trail = props.trail,
        .radius = if (polar) |p| p.radius else null,
        .angle = if (polar) |p| p.angle else null,
        .travel = travel: {
            const point = props.point orelse break :travel null;
            const previous = props.previous orelse break :travel null;
            break :travel std.math.hypot(point.x - previous.x, point.y - previous.y);
        },
    };
}

const Polar = struct {
    radius: f64,
    angle: f64,

    fn of(point: Point) Polar {
        return .{
            .radius = std.math.hypot(point.x, point.y),
            .angle = std.math.atan2(point.y, point.x) * 180 / std.math.pi,
        };
    }
};

/// Radii of the polar rings on a plot of the standard size.
const rings = [_]f64{ 57, 38.5, 19.5 };
/// Room between the quadrant names and the edges of the plot.
const inset: dvui.Point = .{ .x = 5, .y = 4 };

fn drawPlot(src: std.lang.SourceLocation, props: Props, side: u31) void {
    const arena = dvui.currentWindow().arena();
    const tokens = theme.current();
    const om = props.om;
    const samples = path(arena, props);
    const length: f32 = @floatFromInt(side);
    var wd: dvui.WidgetData = .init(src, .{}, .{
        .name = "Grid plot",
        .role = .image,
        .label = .{ .text = describe(arena, props, samples.len) },
        .min_size_content = .all(length),
    });
    wd.register();
    const rs = wd.contentRectScale();
    var painter: Painter = .init(rs);
    const clip = dvui.clip(painter.physical(0, 0, length, length));
    defer dvui.clipSet(clip);

    const middle = whole(@as(f64, length) / 2);
    if (props.system == .cartesian) painter.border(0, 0, side, side, 1, tokens.line);
    if (om.divisions) switch (props.system) {
        .cartesian => drawDivisions(&painter, side),
        .polar => for (rings) |radius| {
            const scaled = range.round(radius * length / position.plot_size * 2) / 2 - 0.5;
            ring.draw(&painter, length / 2, length / 2, scaled, tokens.muted);
        },
    };
    if (om.axes) {
        painter.rect(0, middle, side, 1, tokens.muted);
        painter.rect(middle, 0, 1, side, tokens.muted);
    }
    if (om.center orelse true) mark(&painter, .plus, .{ .x = middle, .y = middle });
    if (om.quadrants) |names| {
        // Text has a place in the order of painting, so the shapes before it go out first.
        painter.finish();
        drawQuadrants(rs, names, length);
    }
    if (samples.len >= 2) drawTravel(arena, &painter, props, samples, side);
    if (om.previous) if (props.previous) |previous| mark(&painter, .outline, project(props, previous, side));
    if (om.point) if (props.point) |point| mark(&painter, .square, project(props, point, side));
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

/// Dotted lines at each eighth, leaving the axes to the center. Dots fall on every fourth pixel.
fn drawDivisions(painter: *Painter, side: i32) void {
    const color = theme.current().line;
    for ([_]f64{ 1, 2, 3, 5, 6, 7 }) |eighth| {
        const at = whole(eighth * @as(f64, @floatFromInt(side)) / 8);
        var along: i32 = 4;
        while (along < side - 3) : (along += 4) {
            painter.rect(at, along, 1, 1, color);
            painter.rect(along, at, 1, 1, color);
        }
    }
}

fn drawQuadrants(rs: dvui.RectScale, names: Quadrants, length: f32) void {
    const body = text.body;
    // The names align in two columns, each as wide as its longer name.
    const right = length - inset.x - @max(body.width(names.upper_right), body.width(names.lower_right));
    const low = length - inset.y - 13;
    text.paint(rs, names.upper_left, inset.x, inset.y, .{ .color = theme.tone(.pink), .dy = 1 });
    text.paint(rs, names.upper_right, right, inset.y, .{ .color = theme.tone(.blue), .dy = 1 });
    text.paint(rs, names.lower_left, inset.x, low, .{ .color = theme.tone(.red), .dy = 1 });
    text.paint(rs, names.lower_right, right, low, .{ .color = theme.tone(.green), .dy = 1 });
}

/// Two pixels on, two off.
fn drawTravel(arena: std.mem.Allocator, painter: *Painter, props: Props, samples: []const Point, side: u31) void {
    const projected = arena.alloc(position.Pixel, samples.len) catch return;
    for (projected, samples) |*pixel, sample| pixel.* = project(props, sample, side);
    // A single jump leaves room for the outline of the previous point.
    const first: usize, const end: usize = if (props.trail != null) .{ 0, std.math.maxInt(usize) } else .{
        8, @max(@abs(projected[0].x - projected[1].x), @abs(projected[0].y - projected[1].y)) -| 2,
    };
    var dots: position.PathIterator = .{ .points = projected };
    while (dots.next()) |dot| {
        if (dot.step >= first and dot.step < end and dot.step % 4 < 2) painter.rect(dot.x, dot.y, 1, 1, theme.tone(.green));
    }
}

fn mark(painter: *Painter, shape: marker.Shape, at: position.Pixel) void {
    const picture = shape.picture();
    painter.art(picture, at.x - picture.width / 2, at.y - picture.height / 2, theme.tone(shape.tone()));
}

fn project(props: Props, point: Point, side: u31) position.Pixel {
    return contract.check("grid", position.project(point, props.x_range, props.y_range, side));
}

/// The samples of the trail: yours, or the last movement.
fn path(arena: std.mem.Allocator, props: Props) []const Point {
    const shown = props.om.trail orelse (props.trail != null);
    if (!shown) return &.{};
    if (props.trail) |trail| return trail;
    const point = props.point orelse return &.{};
    const previous = props.previous orelse return &.{};
    return arena.dupe(Point, &.{ previous, point }) catch &.{};
}

fn describe(arena: std.mem.Allocator, props: Props, samples: usize) []const u8 {
    const name = @tagName(props.system);
    return print: {
        var parts: std.ArrayList(u8) = .empty;
        parts.print(arena, "{s} grid", .{name}) catch break :print name;
        if (props.om.point) if (props.point) |point| {
            parts.print(arena, ", X {d}, Y {d}", .{ point.x, point.y }) catch break :print name;
        };
        if (props.om.previous) if (props.previous) |point| {
            parts.print(arena, ", previous X {d}, Y {d}", .{ point.x, point.y }) catch break :print name;
        };
        if (samples > 0) parts.print(arena, ", {d} trail samples", .{samples}) catch break :print name;
        break :print parts.items;
    };
}

fn drawReadings(src: std.lang.SourceLocation, props: Props, reading: Reading, point: Point, side: u31) void {
    const both = props.display == .both;
    // Beside a plot, the first pair sits next to the horizontal axis.
    const top: f32 = if (both) @floor(@as(f32, @floatFromInt(side)) / 2) - 25 else 0;
    const column = layout.column(src, .{ .gap = 4 }, .{ .padding = .{ .y = @max(0, top) } });
    defer column.deinit();
    if (both and props.om.system) {
        const name, const tone: types.Tone = switch (props.system) {
            .cartesian => .{ "CARTESIAN", .blue },
            .polar => .{ "POLAR", .green },
        };
        const over = column.wd.options.padding.?.y;
        label.draw(@src(), .{ .text = name, .tone = tone }, .{ .rect = .{ .y = 8 - over } });
    }
    drawPair(@src(), props.system, point, false);
    if (props.om.previous) if (props.previous) |previous| drawPair(@src(), props.system, previous, true);
    const title, const measured = switch (props.om.distance) {
        .off => return,
        .radius => .{ "RADIUS", reading.radius },
        .travel => .{ "MOVED", reading.travel },
    };
    const row = layout.row(@src(), .{ .gap = 4, .cross = .center }, .{});
    defer row.deinit();
    label.draw(@src(), .{ .text = title, .tone = .muted }, .{});
    figure(@src(), measured orelse return, false);
}

fn drawPair(src: std.lang.SourceLocation, system: System, point: Point, prior: bool) void {
    const row = layout.row(src, .{ .gap = 12, .cross = .center }, .{});
    defer row.deinit();
    if (prior) label.draw(@src(), .{ .text = "PREV", .tone = .muted }, .{});
    switch (system) {
        .cartesian => {
            coordinate(@src(), "X", point.x, false);
            coordinate(@src(), "Y", point.y, false);
        },
        .polar => {
            const polar: Polar = .of(point);
            coordinate(@src(), "R", polar.radius, false);
            coordinate(@src(), "A", polar.angle, true);
        },
    }
}

fn coordinate(src: std.lang.SourceLocation, name: []const u8, number: f64, degrees: bool) void {
    const row = layout.row(src, .{ .gap = 2, .cross = .center }, .{});
    defer row.deinit();
    label.draw(@src(), .{ .text = name, .tone = .muted }, .{});
    figure(@src(), number, degrees);
}

fn figure(src: std.lang.SourceLocation, number: f64, degrees: bool) void {
    value.draw(src, .{
        .value = .{ .number = number },
        .format = format,
        .treatment = .plain,
        .om = .{ .unit = if (degrees) .{ .text = "°" } else .off },
    }, .{});
}

/// At most two decimals, and at least two characters: 05, -12, 22.62.
fn format(arena: std.mem.Allocator, number: f64) std.mem.Allocator.Error![]const u8 {
    const scaled = range.round(@abs(number) * 100) / 100;
    const digits = try arena.print("{d}", .{scaled});
    return arena.print("{s}{s}{s}", .{
        if (number < 0 and scaled > 0) "-" else "",
        if (digits.len < 2) "0" else "",
        digits,
    });
}

fn whole(number: f64) i32 {
    return @intFromFloat(range.round(number));
}

test "coordinates read with two characters at least" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const cases = [_]struct { f64, []const u8 }{
        .{ 5, "05" }, .{ -5, "-05" }, .{ 12, "12" }, .{ 22.6198, "22.62" }, .{ -0.001, "00" }, .{ 0.5, "0.5" },
    };
    for (cases) |case| try std.testing.expectEqualStrings(case[1], try format(arena.allocator(), case[0]));
}

test "a reading measures the point and its last movement" {
    const reading = read(.{ .point = .{ .x = 12, .y = 5 }, .previous = .{ .x = 0, .y = 5 } });
    try std.testing.expectEqual(13, reading.radius.?);
    try std.testing.expectEqual(12, reading.travel.?);
    try std.testing.expectApproxEqAbs(22.62, reading.angle.?, 0.001);
    try std.testing.expectEqual(null, read(.{}).travel);
}

test "a trail shows when it is supplied or asked for" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const point: Point = .{ .x = 1, .y = 2 };
    const moved: Props = .{ .point = point, .previous = point };
    var asked = moved;
    asked.om.trail = true;
    var supplied: Props = .{ .trail = &.{ point, point, point } };
    try std.testing.expectEqual(0, path(arena.allocator(), moved).len);
    try std.testing.expectEqual(2, path(arena.allocator(), asked).len);
    try std.testing.expectEqual(3, path(arena.allocator(), supplied).len);
    supplied.om.trail = false;
    try std.testing.expectEqual(0, path(arena.allocator(), supplied).len);
    try std.testing.expectEqualStrings("cartesian grid, 2 trail samples", describe(arena.allocator(), asked, 2));
    asked.om.point = true;
    try std.testing.expectEqualStrings("cartesian grid, X 1, Y 2", describe(arena.allocator(), asked, 0));
}

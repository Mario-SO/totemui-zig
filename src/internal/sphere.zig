//! Places on Earth, and where they land on a plot of whole pixels.
const std = @import("std");
const types = @import("../types.zig");
const countries = @import("../countries.zig").all;
const range = @import("range.zig");
const runs = @import("world.zig").runs;

const LatLon = types.LatLon;
const Pixel = @import("position.zig").Pixel;
const Point = types.Point;

/// How a globe shows the world.
pub const Projection = enum {
    /// As a ball, seen from far away.
    globe,
    /// As a map with straight meridians and parallels.
    flat,
};

/// The flat map leaves out the poles, which it would stretch the most.
const north = 84;
pub const flat_span = 140;

const columns = 360;
const rows = 180;

/// A code for every degree: 0 is water, 1 is land outside the list, n + 2 is `countries[n]`.
const world: [columns * rows]u8 = world: {
    @setEvalBranchQuota(1_000_000);
    var codes: [columns * rows]u8 = undefined;
    var start: usize = 0;
    var i: usize = 0;
    while (i < runs.len) : (i += 3) {
        const run = digit(runs[i]) << 12 | digit(runs[i + 1]) << 6 | digit(runs[i + 2]);
        const length = run & 1023;
        @memset(codes[start..][0..length], run >> 10);
        start += length;
    }
    if (start != codes.len) @compileError("the runs of the world do not cover it");
    const final = codes;
    break :world final;
};

fn digit(byte: u8) u32 {
    return switch (byte) {
        'A'...'Z' => byte - 'A',
        'a'...'z' => byte - 'a' + 26,
        '0'...'9' => byte - '0' + 52,
        '+' => 62,
        else => 63,
    };
}

fn codeAt(place: LatLon) u8 {
    const row: usize = @intFromFloat(std.math.clamp(@floor(90 - place.lat), 0, rows - 1));
    const column: usize = @intFromFloat(@mod(@floor(place.lon + 180), columns));
    return world[row * columns + column];
}

/// The index of the country at a place.
pub fn countryAt(place: LatLon) ?usize {
    const code = codeAt(place);
    return if (code < 2) null else code - 2;
}

/// The index of a country by its code.
pub fn find(id: []const u8) ?usize {
    for (countries, 0..) |country, i| if (std.mem.eql(u8, country.id, id)) return i;
    return null;
}

/// Longitude from -180 up to 180. It rounds as the original does, because cells of a flat map lie
/// right on the borders between degrees.
pub fn wrap(lon: f64) f64 {
    return @rem(@rem(lon + 180, 360) + 360, 360) - 180;
}

/// The globe leaves a small margin inside its square, as the outer ring of a scope does.
pub fn radiusOf(width: i32) i32 {
    return @divFloor(width * 57, 128);
}

fn radians(degrees: f64) f64 {
    return degrees * std.math.pi / 180;
}

fn degreesOf(angle: f64) f64 {
    return angle * 180 / std.math.pi;
}

/// How a cell of land is drawn.
pub const Ink = enum {
    /// Solid.
    land,
    /// Every other cell, where the globe curves away.
    rim,
    /// In the color of the lit country.
    region,
};

pub const Cell = struct { column: i32, row: i32, ink: Ink };

/// A place under a point, and how near it is: from 0 at the rim of the globe to 1 at its center.
pub const Spot = struct { place: LatLon, depth: f64 };

/// A plot, and the place in the middle of it.
pub const View = struct {
    projection: Projection,
    width: i32,
    height: i32,
    center: LatLon,

    /// Where a place lands, or nothing when it is out of sight.
    pub fn project(view: View, place: LatLon) ?Pixel {
        const width: f64 = @floatFromInt(view.width);
        const height: f64 = @floatFromInt(view.height);
        if (view.projection == .flat) {
            const x = range.round((wrap(place.lon - view.center.lon) + 180) / 360 * width);
            const y = range.round((north - place.lat) / flat_span * height);
            if (y < 0 or y >= height) return null;
            return .{ .x = @intFromFloat(@min(x, width - 1)), .y = @intFromFloat(y) };
        }
        const radius: f64 = @floatFromInt(radiusOf(view.width));
        const tilt = radians(view.center.lat);
        const lat = radians(place.lat);
        const lon = radians(place.lon - view.center.lon);
        if (@sin(tilt) * @sin(lat) + @cos(tilt) * @cos(lat) * @cos(lon) <= 0.02) return null;
        const y = range.round(width / 2 - radius * (@cos(tilt) * @sin(lat) - @sin(tilt) * @cos(lat) * @cos(lon)));
        if (y >= height) return null;
        return .{ .x = @intFromFloat(range.round(width / 2 + radius * @cos(lat) * @sin(lon))), .y = @intFromFloat(y) };
    }

    /// The place under a point, with positive `y` down.
    pub fn unproject(view: View, point: Point) ?Spot {
        const width: f64 = @floatFromInt(view.width);
        if (view.projection == .flat) {
            const height: f64 = @floatFromInt(view.height);
            return .{ .depth = 1, .place = .{
                .lat = north - point.y / height * flat_span,
                .lon = wrap(point.x / width * 360 - 180 + view.center.lon),
            } };
        }
        const radius: f64 = @floatFromInt(radiusOf(view.width));
        const x = (point.x - width / 2) / radius;
        const y = (width / 2 - point.y) / radius;
        const flat = x * x + y * y;
        if (flat >= 1) return null;
        const depth = @sqrt(1 - flat);
        const sin = @sin(radians(view.center.lat));
        const cos = @cos(radians(view.center.lat));
        return .{ .depth = depth, .place = .{
            .lat = degreesOf(std.math.asin(std.math.clamp(y * cos + depth * sin, -1, 1))),
            .lon = wrap(view.center.lon + degreesOf(std.math.atan2(x, depth * cos - y * sin))),
        } };
    }

    /// The cells of land that show. `region` is the index of the lit country.
    pub fn land(view: View, cell: i32, region: ?usize) Land {
        return .{
            .view = view,
            .cell = cell,
            .region = region,
            .columns = @divFloor(view.width + cell - 1, cell),
            .rows = @divFloor(view.height + cell - 1, cell),
        };
    }

    /// The shortest way from one place to another.
    pub fn route(view: View, from: LatLon, to: LatLon) Route {
        const a = vector(from);
        const b = vector(to);
        const angle = std.math.acos(std.math.clamp(@reduce(.Add, a * b), -1, 1));
        // Every route between opposite ends of the globe is equally short, so none is drawn.
        const drawn = angle >= 1e-6 and std.math.pi - angle >= 1e-6;
        return .{
            .view = view,
            .a = a,
            .b = b,
            .angle = angle,
            .count = if (drawn) @intFromFloat(@max(2, @ceil(degreesOf(angle) / 3))) else 0,
        };
    }
};

pub const Land = struct {
    view: View,
    cell: i32,
    region: ?usize,
    columns: i32,
    rows: i32,
    column: i32 = 0,
    row: i32 = 0,

    pub fn next(cells: *Land) ?Cell {
        const side: f64 = @floatFromInt(cells.cell);
        while (cells.row < cells.rows) : ({
            cells.row += 1;
            cells.column = 0;
        }) while (cells.column < cells.columns) {
            const column = cells.column;
            cells.column += 1;
            const spot = cells.view.unproject(.{
                .x = @as(f64, @floatFromInt(column)) * side + side / 2,
                .y = @as(f64, @floatFromInt(cells.row)) * side + side / 2,
            }) orelse continue;
            if (codeAt(spot.place) == 0) continue;
            const lit = cells.region != null and countryAt(spot.place) == cells.region;
            const ink: Ink = if (lit) .region else if (spot.depth < 0.38) .rim else .land;
            return .{ .column = column, .row = cells.row, .ink = ink };
        };
        return null;
    }
};

const Vector = @Vector(3, f64);

fn vector(place: LatLon) Vector {
    const lat = radians(place.lat);
    const lon = radians(place.lon);
    return .{ @cos(lat) * @cos(lon), @cos(lat) * @sin(lon), @sin(lat) };
}

/// A route in pieces: it breaks where it leaves the plot.
pub const Route = struct {
    view: View,
    a: Vector,
    b: Vector,
    angle: f64,
    /// Steps of up to three degrees, or zero when there is nothing to draw.
    count: u8,
    step: u8 = 0,
    points: [longest / 3 + 1]Pixel = undefined,

    const longest = 180;

    /// The pixels of the next piece. They last until the next call.
    pub fn next(route: *Route) ?[]const Pixel {
        while (route.count > 0 and route.step <= route.count) {
            var length: usize = 0;
            while (route.step <= route.count) : (route.step += 1) {
                const pixel = route.view.project(route.at(route.step)) orelse {
                    route.step += 1;
                    break;
                };
                // A jump across half the flat map is its edge.
                if (length > 0 and 2 * @abs(pixel.x - route.points[length - 1].x) > route.view.width) break;
                route.points[length] = pixel;
                length += 1;
            }
            if (length > 1) return route.points[0..length];
        }
        return null;
    }

    fn at(route: *const Route, step: u8) LatLon {
        const along = @as(f64, @floatFromInt(step)) / @as(f64, @floatFromInt(route.count));
        const p: Vector = @splat(@sin((1 - along) * route.angle));
        const q: Vector = @splat(@sin(along * route.angle));
        const place = route.a * p + route.b * q;
        return .{
            .lat = degreesOf(std.math.atan2(place[2], std.math.hypot(place[0], place[1]))),
            .lon = degreesOf(std.math.atan2(place[1], place[0])),
        };
    }
};

/// How far apart two places are, in degrees on the map.
pub fn distance(a: LatLon, b: LatLon) f64 {
    return std.math.hypot(b.lat - a.lat, wrap(b.lon - a.lon));
}

/// The length of a step of `ease`, in milliseconds.
const ease_step = 1000.0 / 15.0;

/// Where a turn is after some milliseconds: about a third of the way there with every fifteenth of a
/// second, and all the way once it is close.
pub fn ease(from: LatLon, to: LatLon, ms: f64) LatLon {
    if (distance(from, to) < 1) return to;
    const share = 1 - std.math.pow(f64, 0.68, ms / ease_step);
    return .{
        .lat = from.lat + (to.lat - from.lat) * share,
        .lon = wrap(from.lon + wrap(to.lon - from.lon) * share),
    };
}

const expectEqual = std.testing.expectEqual;
const expectApprox = std.testing.expectApproxEqAbs;

fn globe(width: i32, height: i32, lat: f64, lon: f64) View {
    return .{ .projection = .globe, .width = width, .height = height, .center = .{ .lat = lat, .lon = lon } };
}

fn flatMap(width: i32, height: i32, lon: f64) View {
    return .{ .projection = .flat, .width = width, .height = height, .center = .{ .lat = 0, .lon = lon } };
}

test "every country has a cell" {
    for (0..countries.len) |i| try std.testing.expect(std.mem.findScalar(u8, &world, @intCast(i + 2)) != null);
}

test "it draws as many cells as the original" {
    // Land, rim and region cells, as the original counts them for the same views.
    const cases = [_]struct { View, i32, ?[]const u8, [3]usize }{
        .{ globe(184, 184, 20, 0), 3, null, .{ 857, 142, 0 } },
        .{ globe(256, 256, 26.2 * 0.6, 29.4), 3, "EGY", .{ 1825, 178, 33 } },
        .{ globe(200, 80, 0, 10), 3, null, .{ 481, 83, 0 } },
        .{ flatMap(360, 140, 0), 4, "BRA", .{ 922, 0, 44 } },
        .{ flatMap(256, 100, 120), 3, null, .{ 888, 0, 0 } },
    };
    for (cases) |case| {
        const view, const cell, const region, const wanted = case;
        var count: [3]usize = @splat(0);
        var land = view.land(cell, if (region) |id| find(id).? else null);
        while (land.next()) |at| count[@backingInt(at.ink)] += 1;
        try expectEqual(wanted, count);
    }
}

test "places land on pixels and come back" {
    const view = globe(256, 256, 20, 0);
    try expectEqual(Pixel{ .x = 128, .y = 128 }, view.project(.{ .lat = 20, .lon = 0 }).?);
    try expectEqual(Pixel{ .x = 122, .y = 88 }, view.project(.{ .lat = 40.4, .lon = -3.7 }).?);
    try expectEqual(null, view.project(.{ .lat = -20, .lon = 180 }));
    const spot = view.unproject(.{ .x = 178, .y = 108 }).?;
    try expectApprox(27.795209, spot.place.lat, 1e-5);
    try expectApprox(29.722659, spot.place.lon, 1e-5);
    try expectApprox(0.881393, spot.depth, 1e-5);
    try std.testing.expectEqualStrings("EGY", countries[countryAt(spot.place).?].id);
    try expectEqual(null, view.unproject(.{ .x = 2, .y = 2 }));
    // A horizon cuts off what is below it.
    try expectEqual(null, globe(200, 80, 0, 10).project(.{ .lat = -20, .lon = 10 }));
}

test "a route over the edge of the map comes back on the other side" {
    const view = flatMap(360, 140, 0);
    var route = view.route(.{ .lat = 35, .lon = 140 }, .{ .lat = 37, .lon = -122 });
    const first = route.next().?;
    try expectEqual(12, first.len);
    try expectEqual(Pixel{ .x = 320, .y = 49 }, first[0]);
    try expectEqual(Pixel{ .x = 359, .y = 37 }, first[11]);
    const second = route.next().?;
    try expectEqual(15, second.len);
    try expectEqual(Pixel{ .x = 4, .y = 36 }, second[0]);
    try expectEqual(Pixel{ .x = 58, .y = 47 }, second[14]);
    try expectEqual(null, route.next());
    var opposite = view.route(.{ .lat = 0, .lon = 0 }, .{ .lat = 0, .lon = 180 });
    try expectEqual(null, opposite.next());
}

test "a turn takes the short way and arrives" {
    const from: LatLon = .{ .lat = 0, .lon = 170 };
    const to: LatLon = .{ .lat = 10, .lon = -170 };
    const next = ease(from, to, ease_step);
    try expectApprox(3.2, next.lat, 1e-9);
    try expectApprox(176.4, next.lon, 1e-9);
    // Two steps at once lead to the same place as one after the other.
    try expectApprox(0, distance(ease(from, to, 2 * ease_step), ease(next, to, ease_step)), 1e-9);
    try expectEqual(to, ease(.{ .lat = 9.5, .lon = -170 }, to, ease_step));
}

//! Where the sections of the panel go. Three arrangements are fixed, as the original draws them. A
//! narrower panel lets its sections flow, in an order of its own.
const std = @import("std");

pub const Section = enum {
    levels,
    sequence,
    play,
    mix,
    knobs,
    radar,
    position,
    wheel,
    spectrum,
    values,
    stereo,
    timing,
    pads,
    readings,
    output,
    note,

    pub fn size(section: Section) Size {
        return switch (section) {
            .levels => .{ .w = 182, .h = 155 },
            .sequence => .{ .w = 200, .h = 127 },
            .play => .{ .w = 182, .h = 141 },
            .mix => .{ .w = 136, .h = 240 },
            .knobs => .{ .w = 178, .h = 94 },
            .radar => .{ .w = 223, .h = 128 },
            .position => .{ .w = 128, .h = 128 },
            .wheel => .{ .w = 254, .h = 224 },
            .spectrum => .{ .w = 165, .h = 66 },
            .values => .{ .w = 165, .h = 121 },
            .stereo => .{ .w = 193, .h = 28 },
            .timing => .{ .w = 72, .h = 56 },
            .pads => .{ .w = 256, .h = 88 },
            .readings => .{ .w = 216, .h = 48 },
            .output => .{ .w = 181, .h = 51 },
            .note => .{ .w = 249, .h = 79 },
        };
    }
};

pub const Size = struct { w: f32, h: f32 };
pub const Point = struct { x: f32, y: f32 };
pub const Places = std.EnumArray(Section, Point);

pub const Plan = struct {
    /// Everything together. It can be wider than the room, and scrolls then.
    size: Size,
    places: Places,
};

/// The width at which the panel is whole.
pub const full = 716;

pub fn plan(room: f32) Plan {
    if (room >= 714) return .{ .size = .{ .w = room, .h = 520 }, .places = wide(room) };
    if (room >= 582) {
        const width = @min(room, 600);
        return .{ .size = .{ .w = width, .h = 666 }, .places = medium(width) };
    }
    if (room >= 406) {
        const width = @min(room, 438);
        return .{ .size = .{ .w = width, .h = 949 }, .places = narrow(width) };
    }
    if (room >= 330) return flow(@min(room, 372), &loose);
    return flow(room, &tight);
}

/// Distance from the left that leaves `space` at the right.
fn right(width: f32, section: Section, space: f32) f32 {
    return width - space - section.size().w;
}

fn wide(width: f32) Places {
    return .init(.{
        .levels = .{ .x = 0, .y = 0 },
        .sequence = .{ .x = 188, .y = 0 },
        .play = .{ .x = 394, .y = 0 },
        .mix = .{ .x = right(width, .mix, 0), .y = 0 },
        .knobs = .{ .x = 0, .y = 161 },
        .radar = .{ .x = 188, .y = 133 },
        .position = .{ .x = 448, .y = 144 },
        .wheel = .{ .x = 180, .y = 267 },
        .spectrum = .{ .x = 5, .y = 262 },
        .values = .{ .x = 0, .y = 390 },
        .stereo = .{ .x = 421, .y = 279 },
        .timing = .{ .x = right(width, .timing, 18), .y = 247 },
        .pads = .{ .x = right(width, .pads, 0), .y = 309 },
        .readings = .{ .x = right(width, .readings, 22), .y = 398 },
        .output = .{ .x = 0, .y = 332 },
        .note = .{ .x = 462, .y = 440 },
    });
}

fn medium(width: f32) Places {
    var places = wide(width);
    places.set(.mix, .{ .x = right(width, .mix, 0), .y = 280 });
    places.set(.position, .{ .x = right(width, .position, 16), .y = 146 });
    places.set(.stereo, .{ .x = 200, .y = 497 });
    places.set(.pads, .{ .x = 0, .y = 529 });
    places.set(.readings, .{ .x = 20, .y = 618 });
    places.set(.note, .{ .x = 260, .y = 537 });
    places.set(.timing, .{ .x = right(width, .timing, 0), .y = 540 });
    return places;
}

fn narrow(width: f32) Places {
    var places = wide(width);
    places.set(.sequence, .{ .x = right(width, .sequence, 8), .y = 0 });
    places.set(.stereo, .{ .x = right(width, .stereo, 15), .y = 131 });
    places.set(.radar, .{ .x = right(width, .radar, 0), .y = 165 });
    places.set(.play, .{ .x = 0, .y = 332 });
    places.set(.output, .{ .x = right(width, .output, 23), .y = 299 });
    places.set(.values, .{ .x = right(width, .values, 31), .y = 356 });
    places.set(.wheel, .{ .x = 0, .y = 483 });
    places.set(.position, .{ .x = right(width, .position, 5), .y = 490 });
    places.set(.timing, .{ .x = right(width, .timing, 30), .y = 636 });
    places.set(.mix, .{ .x = right(width, .mix, 0), .y = 709 });
    places.set(.pads, .{ .x = 0, .y = 713 });
    places.set(.readings, .{ .x = 20, .y = 805 });
    places.set(.note, .{ .x = 4, .y = 856 });
    return places;
}

/// A section in the flow, and the space around it.
const Item = struct {
    section: Section,
    top: f32 = 0,
    bottom: f32 = 0,
    left: Margin = .{ .pixels = 0 },
    right: Margin = .{ .pixels = 0 },
    /// Stay at the top of the line. The others sit in its middle.
    raised: bool = false,

    /// `spare` takes a share of the room that is left in the line, like `margin: auto`.
    const Margin = union(enum) { pixels: f32, spare };

    fn pixels(margin: Margin) f32 {
        return switch (margin) {
            .pixels => |amount| amount,
            .spare => 0,
        };
    }

    fn width(item: Item) f32 {
        return pixels(item.left) + item.section.size().w + pixels(item.right);
    }

    fn height(item: Item) f32 {
        return item.top + item.section.size().h + item.bottom;
    }
};

const Flow = struct {
    items: [std.enums.values(Section).len]Item,
    row_gap: f32,
    /// Spread a line over the whole width. Otherwise it sits in the middle.
    spread: bool,
};

const loose: Flow = .{
    .row_gap = 5,
    .spread = true,
    .items = .{
        .{ .section = .levels, .top = 3, .raised = true },
        .{ .section = .mix },
        // Up into the room under the levels.
        .{ .section = .output, .top = -62, .right = .spare },
        .{ .section = .sequence },
        .{ .section = .position, .top = 6 },
        .{ .section = .knobs },
        .{ .section = .spectrum },
        .{ .section = .play },
        .{ .section = .timing },
        .{ .section = .radar, .top = 6, .bottom = 6, .left = .spare, .right = .spare },
        .{ .section = .wheel },
        .{ .section = .values },
        .{ .section = .stereo },
        .{ .section = .pads, .left = .spare, .right = .spare },
        .{ .section = .note, .left = .spare, .right = .spare },
        .{ .section = .readings, .left = .spare },
    },
};

const tight: Flow = .{ .row_gap = gap, .spread = false, .items = .{
    .{ .section = .levels, .right = .spare },
    .{ .section = .mix },
    .{ .section = .position },
    .{ .section = .sequence, .left = .spare },
    .{ .section = .output },
    .{ .section = .play, .right = .spare },
    .{ .section = .radar, .left = .{ .pixels = 2 }, .right = .{ .pixels = 2 } },
    .{ .section = .knobs },
    .{ .section = .wheel },
    .{ .section = .spectrum },
    .{ .section = .values },
    .{ .section = .stereo },
    .{ .section = .timing },
    .{ .section = .pads },
    .{ .section = .readings },
    .{ .section = .note },
} };

const gap = 4;

fn flow(width: f32, rules: *const Flow) Plan {
    var places: Places = .initFill(.{ .x = 0, .y = 0 });
    var used: Size = .{ .w = width, .h = 0 };
    var rest: []const Item = &rules.items;
    while (rest.len > 0) {
        const count = fitting(rest, width);
        if (used.h > 0) used.h += rules.row_gap;
        const height = arrange(rest[0..count], width, rules.spread, used.h, &places);
        used.h += height;
        rest = rest[count..];
    }
    for (rules.items) |item| used.w = @max(used.w, item.width());
    return .{ .size = used, .places = places };
}

/// How many of the items share the first line.
fn fitting(items: []const Item, width: f32) usize {
    var along: f32 = 0;
    for (items, 0..) |item, i| {
        along += item.width() + if (i > 0) @as(f32, gap) else 0;
        if (along > width and i > 0) return i;
    }
    return items.len;
}

/// Place a line, and return its height.
fn arrange(items: []const Item, width: f32, spread: bool, y: f32, places: *Places) f32 {
    var height: f32 = 0;
    var room = width - gap * @as(f32, @floatFromInt(items.len - 1));
    var shares: f32 = 0;
    for (items) |item| {
        height = @max(height, item.height());
        room -= item.width();
        shares += @floatFromInt(@intFromBool(item.left == .spare));
        shares += @floatFromInt(@intFromBool(item.right == .spare));
    }
    room = @max(0, room);
    const share = if (shares > 0) room / shares else 0;
    const between = if (shares == 0 and spread and items.len > 1) room / @as(f32, @floatFromInt(items.len - 1)) else 0;
    var x = if (shares == 0 and !spread) room / 2 else 0;
    for (items) |item| {
        x += if (item.left == .spare) share else Item.pixels(item.left);
        const drop = if (item.raised) 0 else (height - item.height()) / 2;
        places.set(item.section, .{ .x = @round(x), .y = @round(y + drop + item.top) });
        x += item.section.size().w + gap + between;
        x += if (item.right == .spare) share else Item.pixels(item.right);
    }
    return height;
}

fn expectPlaces(room: f32, size: Size, expected: std.enums.EnumFieldStruct(Section, [2]f32, null)) !void {
    const result = plan(room);
    try std.testing.expectEqual(size.w, result.size.w);
    try std.testing.expectApproxEqAbs(size.h, result.size.h, 1);
    inline for (comptime std.enums.values(Section)) |section| {
        const x, const y = @field(expected, @tagName(section));
        const place = result.places.get(section);
        errdefer std.debug.print("{t} at {d}\n", .{ section, room });
        try std.testing.expectApproxEqAbs(x, place.x, 1.1);
        try std.testing.expectApproxEqAbs(y, place.y, 1.1);
    }
}

// The expected places are the ones that a browser gives the original.

test "the whole panel" {
    try expectPlaces(716, .{ .w = 716, .h = 520 }, .{
        .levels = .{ 0, 0 },
        .sequence = .{ 188, 0 },
        .play = .{ 394, 0 },
        .mix = .{ 580, 0 },
        .knobs = .{ 0, 161 },
        .radar = .{ 188, 133 },
        .position = .{ 448, 144 },
        .wheel = .{ 180, 267 },
        .spectrum = .{ 5, 262 },
        .values = .{ 0, 390 },
        .stereo = .{ 421, 279 },
        .timing = .{ 626, 247 },
        .pads = .{ 460, 309 },
        .readings = .{ 478, 398 },
        .output = .{ 0, 332 },
        .note = .{ 462, 440 },
    });
}

test "a panel that is a bit narrower" {
    try expectPlaces(650, .{ .w = 600, .h = 666 }, .{
        .levels = .{ 0, 0 },
        .sequence = .{ 188, 0 },
        .play = .{ 394, 0 },
        .mix = .{ 464, 280 },
        .knobs = .{ 0, 161 },
        .radar = .{ 188, 133 },
        .position = .{ 456, 146 },
        .wheel = .{ 180, 267 },
        .spectrum = .{ 5, 262 },
        .values = .{ 0, 390 },
        .stereo = .{ 200, 497 },
        .timing = .{ 528, 540 },
        .pads = .{ 0, 529 },
        .readings = .{ 20, 618 },
        .output = .{ 0, 332 },
        .note = .{ 260, 537 },
    });
}

test "half a panel" {
    try expectPlaces(500, .{ .w = 438, .h = 949 }, .{
        .levels = .{ 0, 0 },
        .sequence = .{ 230, 0 },
        .play = .{ 0, 332 },
        .mix = .{ 302, 709 },
        .knobs = .{ 0, 161 },
        .radar = .{ 215, 165 },
        .position = .{ 305, 490 },
        .wheel = .{ 0, 483 },
        .spectrum = .{ 5, 262 },
        .values = .{ 242, 356 },
        .stereo = .{ 230, 131 },
        .timing = .{ 336, 636 },
        .pads = .{ 0, 713 },
        .readings = .{ 20, 805 },
        .output = .{ 234, 299 },
        .note = .{ 4, 856 },
    });
}

test "a flow with room to spread" {
    try expectPlaces(390, .{ .w = 372, .h = 1359 }, .{
        .levels = .{ 0, 3 },
        .sequence = .{ 0, 253.5 },
        .play = .{ 0, 488 },
        .mix = .{ 236, 0 },
        .knobs = .{ 0, 389 },
        .radar = .{ 74.5, 640 },
        .position = .{ 244, 256 },
        .wheel = .{ 0, 779 },
        .spectrum = .{ 207, 403 },
        .values = .{ 0, 1008 },
        .stereo = .{ 179, 1054.5 },
        .timing = .{ 300, 530.5 },
        .pads = .{ 58, 1134 },
        .readings = .{ 156, 1311 },
        .output = .{ 0, 188.5 },
        .note = .{ 61.5, 1227 },
    });
}

test "a flow without that room" {
    try expectPlaces(342, .{ .w = 342, .h = 1463 }, .{
        .levels = .{ 0, 3 },
        .sequence = .{ 0, 253.5 },
        .play = .{ 0, 559 },
        .mix = .{ 206, 0 },
        .knobs = .{ 0, 389 },
        .radar = .{ 59.5, 711 },
        .position = .{ 214, 256 },
        .wheel = .{ 0, 850 },
        .spectrum = .{ 0, 488 },
        .values = .{ 0, 1079 },
        .stereo = .{ 0, 1205 },
        .timing = .{ 270, 601.5 },
        .pads = .{ 43, 1238 },
        .readings = .{ 126, 1415 },
        .output = .{ 0, 188.5 },
        .note = .{ 46.5, 1331 },
    });
}

test "a flow in the middle" {
    try expectPlaces(300, .{ .w = 300, .h = 1670 }, .{
        .levels = .{ 0, 0 },
        .sequence = .{ 100, 403 },
        .play = .{ 0, 589 },
        .mix = .{ 16, 159 },
        .knobs = .{ 61, 866 },
        .radar = .{ 38.5, 734 },
        .position = .{ 156, 215 },
        .wheel = .{ 23, 964 },
        .spectrum = .{ 67.5, 1192 },
        .values = .{ 67.5, 1262 },
        .stereo = .{ 15.5, 1401 },
        .timing = .{ 212.5, 1387 },
        .pads = .{ 22, 1447 },
        .readings = .{ 42, 1539 },
        .output = .{ 59.5, 534 },
        .note = .{ 25.5, 1591 },
    });
}

test "a flow that scrolls" {
    try expectPlaces(200, .{ .w = 256, .h = 1834 }, .{
        .levels = .{ 0, 0 },
        .sequence = .{ 0, 535 },
        .play = .{ 0, 721 },
        .mix = .{ 32, 159 },
        .knobs = .{ 11, 998 },
        .radar = .{ 2, 866 },
        .position = .{ 36, 403 },
        .wheel = .{ 0, 1096 },
        .spectrum = .{ 17.5, 1324 },
        .values = .{ 17.5, 1394 },
        .stereo = .{ 3.5, 1519 },
        .timing = .{ 64, 1551 },
        .pads = .{ 0, 1611 },
        .readings = .{ 0, 1703 },
        .output = .{ 9.5, 666 },
        .note = .{ 0, 1755 },
    });
}

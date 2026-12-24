//! A painter that works in whole logical pixels.
//!
//! DVUI's shapes are antialiased paths: right for round buttons, wrong for one-pixel art. The
//! painter snaps every edge to a device pixel and submits all the quads of a widget together, so
//! that a dithered plot costs one draw call.
//!
//!     var painter: Painter = .init(wd.contentRectScale());
//!     defer painter.finish();
//!     painter.rect(0, 0, 4, 4, theme.tone(.blue));
const std = @import("std");
const dvui = @import("dvui");
const Art = @import("art.zig").Art;

const Color = dvui.Color;
const Physical = dvui.Rect.Physical;

pub const Painter = struct {
    /// Physical position of the logical origin, snapped to a device pixel.
    origin: dvui.Point.Physical,
    scale: f32,
    vertexes: std.ArrayList(dvui.Vertex) = .empty,
    indices: std.ArrayList(dvui.Vertex.Index) = .empty,
    bounds: ?Physical = null,

    /// The index type limits one draw call. Stay well inside it.
    const quads_per_batch = 4096;

    pub fn init(rs: dvui.RectScale) Painter {
        return .{ .origin = .{ .x = @round(rs.r.x), .y = @round(rs.r.y) }, .scale = rs.s };
    }

    /// Submit what is left. The memory belongs to the frame's arena.
    pub fn finish(painter: *Painter) void {
        painter.flush();
    }

    /// The device pixels that a logical rectangle covers.
    pub fn physical(painter: *const Painter, x: f32, y: f32, w: f32, h: f32) Physical {
        const left = @round(painter.origin.x + x * painter.scale);
        const top = @round(painter.origin.y + y * painter.scale);
        return .{
            .x = left,
            .y = top,
            .w = @round(painter.origin.x + (x + w) * painter.scale) - left,
            .h = @round(painter.origin.y + (y + h) * painter.scale) - top,
        };
    }

    /// Fill a rectangle. Anything numeric is accepted: positions come from integer maths.
    pub fn rect(painter: *Painter, x: anytype, y: anytype, w: anytype, h: anytype, color: Color) void {
        const area = painter.physical(number(x), number(y), number(w), number(h));
        if (area.w <= 0 or area.h <= 0) return;
        if (dvui.clipGet().intersect(area).empty()) return;
        painter.quad(area, color);
    }

    /// The outline of a rectangle, drawn inside it.
    pub fn border(painter: *Painter, x: anytype, y: anytype, w: anytype, h: anytype, thickness: anytype, color: Color) void {
        const left = number(x);
        const top = number(y);
        const width = number(w);
        const height = number(h);
        const t = number(thickness);
        painter.rect(left, top, width, t, color);
        painter.rect(left, top + height - t, width, t, color);
        painter.rect(left, top + t, t, height - 2 * t, color);
        painter.rect(left + width - t, top + t, t, height - 2 * t, color);
    }

    /// A dither: every other pixel, with the top left one painted. `anchor_x` and `anchor_y` fix the
    /// pattern to a larger shape, so that a part of it keeps the same pixels.
    pub fn checker(painter: *Painter, anchor_x: i32, anchor_y: i32, x: i32, y: i32, w: i32, h: i32, color: Color) void {
        var row = y;
        while (row < y + h) : (row += 1) {
            var column = x + @mod(x - anchor_x + row - anchor_y, 2);
            while (column < x + w) : (column += 2) painter.rect(column, row, 1, 1, color);
        }
    }

    /// A dotted horizontal rule: single pixels, `period` apart.
    pub fn dots(painter: *Painter, x: i32, y: i32, w: i32, period: i32, color: Color) void {
        var column: i32 = 0;
        while (column < w) : (column += period) painter.rect(x + column, y, 1, 1, color);
    }

    pub fn art(painter: *Painter, picture: Art, x: anytype, y: anytype, color: Color) void {
        painter.artTurned(picture, x, y, .none, color);
    }

    pub const Turn = enum { none, quarter, half, three_quarters };

    /// Paint pixel art after turning it clockwise. `x` and `y` place the turned picture.
    pub fn artTurned(painter: *Painter, picture: Art, x: anytype, y: anytype, turn: Turn, color: Color) void {
        const w: usize = picture.width;
        const h: usize = picture.height;
        for (0..h) |row| {
            var column: usize = 0;
            while (column < w) {
                if (!picture.at(column, row)) {
                    column += 1;
                    continue;
                }
                const start = column;
                while (column < w and picture.at(column, row)) column += 1;
                const run = column - start;
                const place: [4]usize = switch (turn) {
                    .none => .{ start, row, run, 1 },
                    .quarter => .{ h - 1 - row, start, 1, run },
                    .half => .{ w - column, h - 1 - row, run, 1 },
                    .three_quarters => .{ row, w - column, 1, run },
                };
                painter.rect(number(x) + number(place[0]), number(y) + number(place[1]), place[2], place[3], color);
            }
        }
    }

    fn quad(painter: *Painter, area: Physical, color: Color) void {
        const arena = dvui.currentWindow().arena();
        const first: dvui.Vertex.Index = @intCast(painter.vertexes.items.len);
        const pma: Color.PMA = .fromColor(color.opacity(dvui.currentWindow().alpha));
        const right = area.x + area.w;
        const bottom = area.y + area.h;
        painter.vertexes.appendSlice(arena, &.{
            .{ .pos = .{ .x = area.x, .y = area.y }, .col = pma },
            .{ .pos = .{ .x = right, .y = area.y }, .col = pma },
            .{ .pos = .{ .x = right, .y = bottom }, .col = pma },
            .{ .pos = .{ .x = area.x, .y = bottom }, .col = pma },
        }) catch return outOfMemory();
        // Counter-clockwise with y going down, or a backend may cull the triangles.
        painter.indices.appendSlice(arena, &.{
            first, first + 2, first + 1, first, first + 3, first + 2,
        }) catch return outOfMemory();
        painter.bounds = if (painter.bounds) |bounds| bounds.unionWith(area) else area;
        if (painter.vertexes.items.len >= quads_per_batch * 4) painter.flush();
    }

    fn flush(painter: *Painter) void {
        const bounds = painter.bounds orelse return;
        dvui.renderTriangles(.{
            .vertexes = painter.vertexes.items,
            .indices = painter.indices.items,
            .bounds = bounds,
        }, null) catch |err| dvui.logError(@src(), err, "totemui could not paint", .{});
        painter.vertexes.clearRetainingCapacity();
        painter.indices.clearRetainingCapacity();
        painter.bounds = null;
    }

    fn outOfMemory() void {
        dvui.log.err("totemui ran out of memory while painting", .{});
    }
};

/// Any number as an f32.
pub fn number(value: anytype) f32 {
    return switch (@typeInfo(@TypeOf(value))) {
        .int, .comptime_int => @floatFromInt(value),
        .float, .comptime_float => @floatCast(value),
        else => @compileError("expected a number, found " ++ @typeName(@TypeOf(value))),
    };
}

test "edges land on device pixels at any scale" {
    const painter: Painter = .init(.{ .r = .{ .x = 10.4, .y = 3.6, .w = 100, .h = 100 }, .s = 1.5 });
    const first = painter.physical(0, 0, 1, 1);
    const second = painter.physical(1, 0, 1, 1);
    try std.testing.expectEqual(10, first.x);
    try std.testing.expectEqual(4, first.y);
    // Neighbours share an edge, with no gap or overlap between them.
    try std.testing.expectEqual(first.x + first.w, second.x);
}

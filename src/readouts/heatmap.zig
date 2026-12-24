//! A table of levels, one shaded cell each.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const contract = @import("../internal/contract.zig");
const frames = @import("../internal/frame.zig");
const identity = @import("../internal/identity.zig");
const layout = @import("../kit/layout.zig");
const number = @import("../internal/number.zig");
const range = @import("../internal/range.zig");
const text = @import("../kit/text.zig");
const Layer = @import("../parallax.zig").Layer;
const Painter = @import("../kit/pixels.zig").Painter;

pub const Row = struct {
    id: []const u8,
    label: []const u8,
    /// One per column. NaN leaves a gap.
    values: []const f64,
};

pub const Reading = struct {
    rows: []const Row,
    columns: []const []const u8,
    min: f64,
    max: f64,
};

pub const Om = struct {
    labels: bool = true,
    /// Name every nth column, or none at 0.
    columns: usize = 1,
    /// The shades from low to high.
    key: bool = false,
};

pub const Props = struct {
    label: []const u8,
    rows: []const Row,
    /// Column names.
    columns: []const []const u8,
    min: f64 = 0,
    max: f64 = 100,
    tone: types.Face = .blue,
    /// Side of a cell in whole pixels, including its gap of one.
    cell: f64 = 12,
    format: ?number.Format = null,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const header = 13;
const label_gap = 8;
/// Line height of the row labels.
const label_line = 11;
const shades = 5;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    contract.require("heatmap", std.math.isFinite(props.min) and std.math.isFinite(props.max) and
        props.min < props.max, "expected finite bounds with min < max");
    const side = contract.check("heatmap", range.pixels(props.cell, 4));
    const reading: Reading = .{ .rows = props.rows, .columns = props.columns, .min = props.min, .max = props.max };
    var frame: frames.Frame(Reading) = .init(src, "Heatmap", props.regions, reading, frames.outside(opts));
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = 4, .cross = .end }, .{});
    defer stack.deinit();
    drawTable(@src(), props, side, frames.inside(opts, props.label));
    if (props.om.key) drawKey(@src(), props, side);
}

fn drawTable(src: std.lang.SourceLocation, props: Props, side: u31, opts: dvui.Options) void {
    var widest: f32 = 0;
    if (props.om.labels) for (props.rows) |row| {
        widest = @max(widest, text.body.width(row.label));
    };
    const left = @ceil(widest) + label_gap;
    const breadth: f32 = @floatFromInt(side);
    const height: f32 = if (props.om.labels) @max(breadth, label_line) else breadth;
    const width = left + breadth * @as(f32, @floatFromInt(props.columns.len));
    const defaults: dvui.Options = .{ .name = "Heatmap table", .role = .table, .min_size_content = .{
        .w = width,
        .h = header + height * @as(f32, @floatFromInt(props.rows.len)),
    } };
    const table = layout.row(src, .{}, defaults.override(opts));
    defer table.deinit();

    {
        const line = layout.row(@src(), .{}, .{ .role = .row, .rect = .{ .w = width, .h = header } });
        defer line.deinit();
        for (props.columns, 0..) |name, i| {
            const wd = place(@src(), i, .column_header, name, .{
                .x = left + breadth * @as(f32, @floatFromInt(i)),
                .w = breadth,
                .h = header,
            });
            const every = props.om.columns;
            // A name may be wider than its cell, so it never sets the width of the column.
            if (every > 0 and i % every == 0) {
                text.paint(wd.contentRectScale(), name, 0, 0, .{ .color = theme.tone(.muted) });
            }
        }
    }

    const pointer = pointerOver(&table.wd);
    for (props.rows, 0..) |row, y| {
        const line = layout.row(@src(), .{}, .{ .id_extra = identity.extra(row.id), .role = .row, .label = .{ .text = row.label }, .rect = .{
            .y = header + height * @as(f32, @floatFromInt(y)),
            .w = width,
            .h = height,
        } });
        defer line.deinit();
        const name = place(@src(), 0, .row_header, row.label, .{ .w = left, .h = height });
        if (props.om.labels) text.paint(name.contentRectScale(), row.label, 0, @floor((height - label_line) / 2), .{
            .color = theme.tone(.muted),
            .line = label_line,
        });
        for (props.columns, 0..) |column, x| {
            const value = if (x < row.values.len) row.values[x] else std.math.nan(f64);
            const known = std.math.isFinite(value);
            const words = if (known) number.text(props.format, value) else "No data";
            const wd = place(@src(), x + 1, .cell, words, .{
                .x = left + breadth * @as(f32, @floatFromInt(x)),
                .w = breadth,
                .h = height,
            });
            const rs = wd.contentRectScale();
            const hovered = if (pointer) |at| rs.r.contains(at) else false;
            const color = if (hovered) theme.tone(.paper) else if (known) tint(props.tone, shade(value, props.min, props.max)) else null;
            if (color) |fill| {
                var painter: Painter = .init(rs);
                painter.rect(0, 0, breadth - 1, height - 1, fill);
                painter.finish();
            }
            if (hovered) dvui.tooltip(@src(), .{
                .active_rect = rs.r,
                .position = .vertical,
                .delay = tooltip_micros,
            }, "{s} {s}: {s}", .{ row.label, column, words }, .{ .id_extra = x });
        }
    }
}

/// About as long as a browser waits before it shows a title.
const tooltip_micros = 500_000;

/// A cell of the table: a place, and something to read.
fn place(src: std.lang.SourceLocation, extra: usize, role: dvui.AccessKit.Role, words: []const u8, rect: dvui.Rect) dvui.WidgetData {
    var wd: dvui.WidgetData = .init(src, .{}, .{
        .id_extra = extra,
        .role = role,
        .label = .{ .text = words },
        .rect = rect,
    });
    wd.register();
    return wd;
}

fn pointerOver(wd: *dvui.WidgetData) ?dvui.Point.Physical {
    if (Layer.decorative()) return null;
    for (dvui.events()) |*event| {
        if (event.evt != .mouse or event.evt.mouse.action != .position) continue;
        if (dvui.eventMatchSimple(event, wd)) return event.evt.mouse.p;
    }
    return null;
}

fn drawKey(src: std.lang.SourceLocation, props: Props, side: u31) void {
    const low = number.text(props.format, props.min);
    const high = number.text(props.format, props.max);
    const start = text.body.width(low) + 6;
    const end = start + @as(f32, @floatFromInt(shades * side)) + 6;
    const height: f32 = @floatFromInt(@max(header, side));
    var wd: dvui.WidgetData = .init(src, .{}, .{
        .name = "Heatmap key",
        .min_size_content = .{ .w = end + text.body.width(high), .h = height },
    });
    wd.register();
    const rs = wd.contentRectScale();
    const style: text.Style = .{ .color = theme.tone(.muted) };
    const line = @floor((height - header) / 2);
    text.paint(rs, low, 0, line, style);
    text.paint(rs, high, end, line, style);
    var painter: Painter = .init(rs);
    const top = @floor((height - @as(f32, @floatFromInt(side))) / 2);
    for (0..shades) |i| {
        const x = start + @as(f32, @floatFromInt(i * side));
        painter.rect(x, top, side - 1, side - 1, tint(props.tone, @intCast(i)));
    }
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

/// The lowest shade means "nothing above the minimum", so faint activity is never lost in it.
fn shade(value: f64, min: f64, max: f64) u3 {
    if (value <= min) return 0;
    return @intFromFloat(@min(4, 1 + @floor((value - min) / (max - min) * 4)));
}

fn tint(tone: types.Face, level: u3) dvui.Color {
    const tokens = theme.current();
    const share: f32 = switch (level) {
        0 => return tokens.panel,
        1 => 0.28,
        2 => 0.52,
        3 => 0.76,
        else => 1,
    };
    return tokens.ink.lerp(tokens.tone(tone.tone()), share);
}

test "faint activity stands apart from none" {
    try std.testing.expectEqual(0, shade(0, 0, 100));
    try std.testing.expectEqual(1, shade(1, 0, 100));
    try std.testing.expectEqual(3, shade(50, 0, 100));
    try std.testing.expectEqual(4, shade(100, 0, 100));
    try std.testing.expectEqual(4, shade(900, 0, 100));
}

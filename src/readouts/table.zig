//! Rows of facts, one of which may be selected.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const controls = @import("../kit/control.zig");
const frames = @import("../internal/frame.zig");
const identity = @import("../internal/identity.zig");
const layout = @import("../kit/layout.zig");
const text = @import("../kit/text.zig");
const value = @import("value.zig");
const Painter = @import("../kit/pixels.zig").Painter;

pub const Align = enum { start, end };

pub const Column = struct { id: []const u8, label: []const u8, @"align": Align = .start };

pub const Cell = union(enum) {
    empty,
    number: f64,
    text: []const u8,
    /// Your own drawing. In a selectable table the row takes the clicks.
    custom: types.Region(Row),
};

pub const Row = struct {
    id: []const u8,
    /// Contents in the order of the columns.
    cells: []const Cell,
    tone: ?types.Tone = null,
    /// Accessible name when the row can be selected. Null is the id.
    label: ?[]const u8 = null,
};

pub const Reading = struct {
    columns: []const Column,
    rows: []const Row,
    selected: ?[]const u8,
};

pub const Om = struct {
    header: bool = true,
    /// A dotted line between rows.
    rules: bool = false,
};

pub const Selected = union(enum) {
    none,
    /// The id of the row to show as selected.
    shown: []const u8,
    /// The same, for people to change: the table writes the id of the row they pick, a slice that must
    /// outlive the frame. It may start empty.
    choice: *[]const u8,
};

pub const Props = struct {
    label: []const u8,
    columns: []const Column,
    /// Every row is laid out on every frame, also those out of view, so pass the last few hundred
    /// rather than all there are.
    rows: []const Row,
    selected: Selected = .none,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Result = types.Result(Reading, []const u8);

const row_height = 16;
/// The top padding, and half of what the 13px line leaves of the rest.
const text_y = 2;
const pad = 4;
const column_gap = 10;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    const before = selectedOf(props) orelse "";
    var result: Result = .{ .reading = read(props) };
    var frame: frames.Frame(Reading) = .init(src, "Table", props.regions, result.reading, frames.outside(opts));
    defer frame.deinit();

    const grid = Grid.of(props, frame.core.wd.id) catch return result;
    const defaults: dvui.Options = .{ .role = .table, .min_size_content = grid.size };
    const table = layout.column(@src(), .{}, defaults.override(frames.inside(opts, props.label)));
    defer table.deinit();
    if (table.wd.accesskit_node()) |node| {
        dvui.AccessKit.nodeSetRowCount(node, props.rows.len + 1);
        dvui.AccessKit.nodeSetColumnCount(node, props.columns.len);
    }

    drawHeader(props, grid);
    // Rows above the picked one are already painted. The refresh lets them see the change.
    var picked: ?types.Source = null;
    for (props.rows, 0..) |row, i| if (drawRow(@src(), props, grid, row, i)) |source| {
        picked = source;
        if (props.selected == .choice) props.selected.choice.* = row.id;
        dvui.refresh(null, @src(), null);
    };
    result.reading = read(props);
    frame.reading = result.reading;
    result.changed = !std.mem.eql(u8, before, result.reading.selected orelse "");
    if (picked) |source| if (result.changed) {
        result.commit = .{ .value = result.reading.selected.?, .source = source };
    };
    return result;
}

fn read(props: Props) Reading {
    return .{ .columns = props.columns, .rows = props.rows, .selected = selectedOf(props) };
}

fn selectedOf(props: Props) ?[]const u8 {
    return switch (props.selected) {
        .none => null,
        .shown => |id| id,
        .choice => |id| if (id.*.len > 0) id.* else null,
    };
}

const Grid = struct {
    size: dvui.Size,
    /// The left edge and the width of what each column holds.
    lefts: []f32,
    widths: []f32,
    /// The top and the height of each row, without its rule.
    tops: []f32,
    heights: []f32,
    /// Sizes that custom cells took on the previous frame, one for each cell.
    measured: []dvui.Size,

    /// Columns are as wide as their widest cell, and rows as high as their highest.
    fn of(props: Props, id: dvui.Id) error{OutOfMemory}!Grid {
        const arena = dvui.currentWindow().arena();
        const columns = props.columns.len;
        var grid: Grid = .{
            .size = .{},
            .lefts = try arena.alloc(f32, columns),
            .widths = try arena.alloc(f32, columns),
            .tops = try arena.alloc(f32, props.rows.len),
            .heights = try arena.alloc(f32, props.rows.len),
            .measured = dvui.dataGetSlice(null, id, "_cells", []dvui.Size) orelse &.{},
        };
        const cells = columns * props.rows.len;
        if (grid.measured.len != cells) {
            const none = try arena.alloc(dvui.Size, cells);
            @memset(none, .{});
            dvui.dataSetSlice(null, id, "_cells", none);
            grid.measured = dvui.dataGetSlice(null, id, "_cells", []dvui.Size) orelse none;
        }
        for (grid.lefts, grid.widths, props.columns, 0..) |*left, *width, column, c| {
            width.* = text.body.width(column.label);
            for (props.rows, 0..) |row, r| width.* = @max(width.*, grid.sizeOf(row, r, c).w);
            left.* = grid.size.w + pad;
            grid.size.w = left.* + width.* + if (c + 1 == columns) @as(f32, pad) else column_gap;
        }
        if (props.om.header) grid.size.h = row_height + 1;
        for (grid.tops, grid.heights, props.rows, 0..) |*top, *height, row, r| {
            if (props.om.rules and r > 0) grid.size.h += 1;
            top.* = grid.size.h;
            height.* = row_height;
            for (0..columns) |c| height.* = @max(height.*, 1 + grid.sizeOf(row, r, c).h);
            grid.size.h += height.*;
        }
        return grid;
    }

    fn sizeOf(grid: Grid, row: Row, r: usize, c: usize) dvui.Size {
        if (c >= row.cells.len) return .{};
        if (row.cells[c] == .custom) return grid.measured[r * grid.lefts.len + c];
        return .width(text.body.width(stringOf(row.cells[c])));
    }

    /// The left edge of content in a column.
    fn place(grid: Grid, column: Column, c: usize, width: f32) f32 {
        return grid.lefts[c] + if (column.@"align" == .end) grid.widths[c] - width else 0;
    }
};

fn stringOf(cell: Cell) []const u8 {
    return switch (cell) {
        .empty, .custom => "",
        .number => |number| (value.Content{ .number = number }).string(null),
        .text => |string| string,
    };
}

/// A child with a fixed place, which the table's own size already covers.
fn slot(src: std.lang.SourceLocation, opts: dvui.Options) dvui.WidgetData {
    var wd: dvui.WidgetData = .init(src, .{}, opts);
    wd.register();
    return wd;
}

fn drawHeader(props: Props, grid: Grid) void {
    for (props.columns, grid.lefts, grid.widths, 0..) |column, left, width, c| {
        // Without a header the names are still there for assistive technology.
        const shown = props.om.header;
        const wd = slot(@src(), .{
            .id_extra = identity.extra(column.id),
            .name = "Table column",
            .role = .column_header,
            .label = .{ .text = column.label },
            .rect = .{ .x = left, .y = 0, .w = width, .h = if (shown) row_height else 0 },
        });
        if (wd.accesskit_node()) |node| dvui.AccessKit.nodeSetColumnIndex(node, c);
        if (!shown) continue;
        const x = grid.place(column, c, text.body.width(column.label)) - left;
        text.paint(wd.contentRectScale(), column.label, x, text_y, .{ .color = theme.tone(.muted) });
    }
    if (!props.om.header) return;
    const table = dvui.parentGet().data();
    var painter: Painter = .init(table.contentRectScale());
    painter.rect(0, row_height, grid.size.w, 1, theme.current().line);
    painter.finish();
}

fn drawRow(src: std.lang.SourceLocation, props: Props, grid: Grid, row: Row, r: usize) ?types.Source {
    const rect: dvui.Rect = .{ .x = 0, .y = grid.tops[r], .w = grid.size.w, .h = grid.heights[r] };
    var clicked: ?types.Source = null;
    if (props.om.rules and r > 0) {
        var rule: Painter = .init(dvui.parentGet().data().contentRectScale());
        rule.dots(0, @intFromFloat(rect.y - 1), @intFromFloat(rect.w), 2, theme.current().line);
        rule.finish();
    }
    if (props.selected == .choice) {
        const arena = dvui.currentWindow().arena();
        var control: controls.Control = undefined;
        control.init(src, .{ .size = rect.size() }, .{
            .id_extra = identity.extra(row.id),
            .rect = rect,
            .tag = if (dvui.parentGet().data().options.tag) |tag| arena.print("{s} {s}", .{ tag, row.id }) catch null else null,
            .label = .{ .text = arena.print("Select {s}", .{row.label orelse row.id}) catch row.id },
        });
        defer control.deinit();
        clicked = control.click();
        const on = clicked != null or isSelected(props, row);
        access.toggled(&control.wd, on);
        var painter: Painter = .init(control.wd.contentRectScale());
        if (on) {
            painter.rect(0, 0, rect.w, rect.h, theme.tone(.paper));
        } else if (control.hovered) {
            painter.rect(0, 0, rect.w, rect.h, theme.current().panel);
        }
        if (control.ring()) painter.border(0, 0, rect.w, rect.h, 1, theme.tone(.blue));
        painter.finish();
    } else if (isSelected(props, row)) {
        var painter: Painter = .init(dvui.parentGet().data().contentRectScale());
        painter.rect(0, rect.y, rect.w, rect.h, theme.tone(.paper));
        painter.finish();
    }

    const on = clicked != null or isSelected(props, row);
    const color = if (on) theme.current().ink else theme.tone(row.tone orelse .paper);
    for (props.columns, 0..) |column, c| {
        if (c >= row.cells.len) break;
        drawCell(grid, row, r, column, c, color);
    }
    return clicked;
}

fn isSelected(props: Props, row: Row) bool {
    return std.mem.eql(u8, row.id, selectedOf(props) orelse return false);
}

fn drawCell(grid: Grid, row: Row, r: usize, column: Column, c: usize, color: dvui.Color) void {
    const index = r * grid.lefts.len + c;
    // What a custom cell holds keeps the focus while the table is sorted.
    const id = identity.both(row.id, column.id);
    const size = grid.sizeOf(row, r, c);
    const rect: dvui.Rect = .{
        .x = grid.place(column, c, size.w),
        .y = grid.tops[r],
        .w = size.w,
        .h = grid.heights[r],
    };
    if (row.cells[c] == .custom) {
        const box = layout.row(@src(), .{}, .{ .id_extra = id, .rect = rect, .padding = .{ .y = 1 } });
        defer {
            // The box learns its size while it is drawn. A change needs another frame.
            const inner = box.wd.id;
            box.deinit();
            const took = dvui.minSizeGet(inner) orelse dvui.Size{};
            const now: dvui.Size = .{ .w = took.w, .h = @max(0, took.h - 1) };
            if (!std.meta.eql(now, grid.measured[index])) dvui.refresh(null, @src(), inner);
            grid.measured[index] = now;
        }
        return row.cells[c].custom.draw(row);
    }
    const string = stringOf(row.cells[c]);
    const wd = slot(@src(), .{
        .id_extra = id,
        .name = "Table cell",
        .role = .cell,
        .label = .{ .text = string },
        .rect = rect,
    });
    if (wd.accesskit_node()) |node| {
        dvui.AccessKit.nodeSetRowIndex(node, r + 1);
        dvui.AccessKit.nodeSetColumnIndex(node, c);
    }
    const y = text_y + @floor((rect.h - row_height) / 2);
    text.paint(wd.contentRectScale(), string, 0, y, .{ .color = color });
}

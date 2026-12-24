//! A pattern of steps, painted by pressing and dragging.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const art = @import("../kit/art.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../kit/control.zig");
const dim = @import("../internal/dim.zig");
const frames = @import("../internal/frame.zig");
const identity = @import("../internal/identity.zig");
const keys = @import("../internal/keys.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../kit/layout.zig");
const plot = @import("../internal/plot.zig");
const range = @import("../internal/range.zig");
const Painter = @import("../kit/pixels.zig").Painter;

pub const Track = struct {
    id: []const u8,
    label: []const u8,
    /// Spoken name, when the label is an abbreviation.
    name: ?[]const u8 = null,
    tone: types.Tone = .paper,
};

/// One row per track and one column per step.
pub const Pattern = []const []bool;

pub const Reading = struct {
    tracks: []const Track,
    value: Pattern,
    step: ?usize,
    /// A stroke is under way.
    active: bool,
    disabled: bool,
};

pub const Om = struct {
    labels: bool = true,
    /// A lamp below every step, lit for the one now playing.
    lamps: bool = false,
    /// A line through the step now playing.
    playhead: bool = false,
};

pub const Props = struct {
    label: []const u8,
    tracks: []const Track,
    /// The grid writes into these rows.
    value: Pattern,
    /// The step now playing, counted from zero.
    step: ?usize = null,
    /// Steps in a beat. The first of each is brighter.
    group: usize = 4,
    /// Side of a cell in whole pixels, including its gap of one.
    cell: f64 = 16,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},

    fn columns(props: Props) usize {
        return if (props.value.len == 0) 0 else props.value[0].len;
    }

    fn playing(props: Props) ?usize {
        const step = props.step orelse return null;
        return if (step < props.columns()) step else null;
    }

    fn read(props: Props, active: bool) Reading {
        return .{
            .tracks = props.tracks,
            .value = props.value,
            .step = props.step,
            .active = active,
            .disabled = props.disabled,
        };
    }
};

/// A commit holds the same rows as `Props.value`.
pub const Result = types.Result(Reading, Pattern);

const Cell = struct {
    row: usize = 0,
    column: usize = 0,

    /// The cell under a pointer, or the nearest one.
    fn at(pointer: controls.Pointer, side: u31, rows: usize, columns: usize) Cell {
        return .{ .row = index(pointer.y, side, rows), .column = index(pointer.x, side, columns) };
    }

    fn index(place: f32, side: u31, count: usize) usize {
        const last: f32 = @floatFromInt(count - 1);
        return @intFromFloat(std.math.clamp(@floor(place / @as(f32, @floatFromInt(side))), 0, last));
    }
};

const State = struct {
    stroke: ?Stroke = null,
    /// The cell that Tab goes to.
    home: Cell = .{},

    /// Every cell of a stroke gets the same state.
    const Stroke = struct {
        on: bool,
        last: Cell,
        /// The shape of the pattern that it began on.
        rows: usize,
        columns: usize,
    };
};

const lamp_padding = 3;
const lamp_height = 10;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    const columns = props.columns();
    contract.require("step_grid", props.value.len == props.tracks.len and for (props.value) |row| {
        if (row.len != columns) break false;
    } else true, "expected one row per track, all the same length");
    contract.require("step_grid", props.group > 0, "expected at least one step in a group");
    const side = contract.check("step_grid", range.pixels(props.cell, 8));
    var result: Result = .{ .reading = props.read(false) };
    var frame: frames.Frame(Reading) = .init(src, "StepGrid", props.regions, result.reading, frames.outside(opts));
    defer frame.deinit();
    const named = frames.inside(opts, props.label);
    const board = layout.row(@src(), .{ .gap = 6 }, .{ .role = .group, .label = named.label });
    defer board.deinit();
    const outer = theme.set(dim.tokens(props.disabled));
    defer _ = theme.set(outer);

    if (props.om.labels) {
        const names = layout.column(@src(), .{}, .{});
        defer names.deinit();
        for (props.tracks) |track| {
            const line = layout.row(@src(), .{ .cross = .center }, .{
                .id_extra = identity.extra(track.id),
                .min_size_content = .{ .h = @floatFromInt(side) },
            });
            defer line.deinit();
            label.draw(@src(), .{ .text = track.label, .tone = .muted }, .{});
        }
    }
    result = drawCells(@src(), props, side, named);
    frame.reading = result.reading;
    return result;
}

fn drawCells(src: std.lang.SourceLocation, props: Props, side: u31, opts: dvui.Options) Result {
    const rows = props.tracks.len;
    const columns = props.columns();
    const size: dvui.Size = .{ .w = @floatFromInt(columns * side), .h = @floatFromInt(rows * side) };
    const lamps: f32 = if (props.om.lamps) lamp_padding + lamp_height else 0;
    const canvas = layout.row(src, .{}, .{ .min_size_content = .{ .w = size.w, .h = size.h + lamps } });
    defer canvas.deinit();
    if (rows == 0 or columns == 0) return .{ .reading = props.read(false) };

    var surface: controls.Control = undefined;
    surface.init(@src(), .{ .size = size, .disabled = props.disabled }, plot.cover(size, opts));
    defer surface.deinit();
    const state = dvui.dataGetPtrDefault(null, surface.wd.id, "_grid", State, .{});
    var result: Result = .{ .reading = undefined };
    // A pattern of another shape is another pattern, so there is nothing to restore in it.
    if (state.stroke) |edit| if (edit.rows != rows or edit.columns != columns) {
        state.stroke = null;
    };
    // DVUI forgets what a frame does not ask for.
    if (state.stroke != null) _ = initial(surface.wd.id, props.value);

    while (surface.next()) |input| switch (input) {
        .press => |pointer| {
            const at: Cell = .at(pointer, side, rows, columns);
            remember(surface.wd.id, props.value);
            state.home = at;
            state.stroke = .{ .on = !props.value[at.row][at.column], .last = at, .rows = rows, .columns = columns };
            if (stroke(props.value, at, at, state.stroke.?.on)) result.changed = true;
        },
        .drag => |pointer| if (state.stroke) |*edit| {
            const at: Cell = .at(pointer, side, rows, columns);
            if (stroke(props.value, edit.last, at, edit.on)) result.changed = true;
            edit.last = at;
        },
        .release => if (state.stroke != null) {
            state.stroke = null;
            if (differs(surface.wd.id, props.value)) result.commit = .{ .value = props.value, .source = .pointer };
        },
        .cancel => if (cancel(surface.wd.id, state, props.value)) {
            result.changed = true;
        },
        else => {},
    };
    // The pattern can shrink between frames.
    state.home = .{ .row = @min(state.home.row, rows - 1), .column = @min(state.home.column, columns - 1) };

    const arena = dvui.currentWindow().arena();
    const looks = arena.alloc(Look, rows * columns) catch @panic("OOM");
    const start = state.home;
    for (props.tracks, 0..) |track, row| for (0..columns) |column| {
        const i = row * columns + column;
        const at: Cell = .{ .row = row, .column = column };
        const word = arena.print("{s} step {d}", .{ track.name orelse track.label, column + 1 }) catch track.label;
        const stop = std.meta.eql(at, start);
        var control: controls.Control = undefined;
        const inner: dvui.Size = .all(@floatFromInt(side - 1));
        control.init(@src(), .{
            .size = inner,
            .disabled = props.disabled,
            .keys = .{ .activate = true, .travel = true },
        }, .{
            .id_extra = identity.within(track.id, column),
            .label = .{ .text = word },
            .tab_index = plot.tabIndex(stop, opts),
            .rect = .{
                .x = @floatFromInt(column * side),
                .y = @floatFromInt(row * side),
                .w = inner.w,
                .h = inner.h,
            },
        });
        defer control.deinit();
        if (stop) plot.handOver(&surface, &control);
        // The focus goes along when the tracks change order, and Tab returns to it there.
        if (control.focused()) state.home = at;
        var toggled = false;
        while (control.next()) |input| switch (input) {
            // Assistive technology clicks a cell. The pointer's own press goes to the plot.
            .release => |pointer| if (control.contains(pointer)) {
                toggled = true;
            },
            .key => |key| if (key.code == .escape) {
                if (state.stroke == null) continue;
                control.consume();
                if (cancel(surface.wd.id, state, props.value)) result.changed = true;
            } else if (key.action == .down and key.matchBind("activate")) {
                control.consume();
                toggled = true;
            } else if (travel(key, at, rows, columns)) |next| {
                control.consume();
                state.home = next;
            },
            else => {},
        };
        if (toggled and state.stroke == null) {
            state.home = at;
            props.value[row][column] = !props.value[row][column];
            result.changed = true;
            result.commit = .{ .value = props.value, .source = .keyboard };
        }
        access.toggled(&control.wd, props.value[row][column]);
        looks[i] = .{ .id = control.wd.id, .hovered = control.hovered, .ring = control.ring() };
    };
    if (!std.meta.eql(state.home, start)) {
        const next = looks[state.home.row * columns + state.home.column].id;
        dvui.focusWidget(next, null, null);
    }

    result.reading = props.read(state.stroke != null);
    paint(canvas.wd.contentRectScale(), props, side, looks, state.stroke == null);
    return result;
}

/// Where an arrow, Home or End leads from a cell. It stops at the edges.
fn travel(key: dvui.Event.Key, from: Cell, rows: usize, columns: usize) ?Cell {
    if (!keys.plain(key)) return null;
    var next = from;
    switch (key.code) {
        .left => next.column -|= 1,
        .right => next.column = @min(next.column + 1, columns - 1),
        .up => next.row -|= 1,
        .down => next.row = @min(next.row + 1, rows - 1),
        .home => next.column = 0,
        .end => next.column = columns - 1,
        else => return null,
    }
    return next;
}

/// Paint every cell between two. A fast drag skips cells between events.
fn stroke(pattern: Pattern, from: Cell, to: Cell, on: bool) bool {
    const across: f64 = @floatFromInt(@as(i64, @intCast(to.column)) - @as(i64, @intCast(from.column)));
    const down: f64 = @floatFromInt(@as(i64, @intCast(to.row)) - @as(i64, @intCast(from.row)));
    const count = @max(@abs(across), @abs(down), 1);
    var changed = false;
    var i: f64 = 0;
    while (i <= count) : (i += 1) {
        const row: usize = @intFromFloat(range.round(@as(f64, @floatFromInt(from.row)) + down * i / count));
        const column: usize = @intFromFloat(range.round(@as(f64, @floatFromInt(from.column)) + across * i / count));
        const cell = &pattern[row][column];
        if (cell.* != on) changed = true;
        cell.* = on;
    }
    return changed;
}

/// Keep a copy of the pattern, for Escape and to tell whether a stroke changed anything.
fn remember(id: dvui.Id, pattern: Pattern) void {
    const copy = std.mem.concat(dvui.currentWindow().arena(), bool, pattern) catch return;
    dvui.dataSetSlice(null, id, "_initial", copy);
}

fn initial(id: dvui.Id, pattern: Pattern) ?[]const bool {
    const copy = dvui.dataGetSlice(null, id, "_initial", []bool) orelse return null;
    return if (copy.len == pattern.len * pattern[0].len) copy else null;
}

fn differs(id: dvui.Id, pattern: Pattern) bool {
    const copy = initial(id, pattern) orelse return true;
    for (pattern, 0..) |row, i| {
        if (!std.mem.eql(bool, row, copy[i * row.len ..][0..row.len])) return true;
    }
    return false;
}

/// End a stroke and restore what it painted. Returns whether anything changed.
fn cancel(id: dvui.Id, state: *State, pattern: Pattern) bool {
    if (state.stroke == null) return false;
    state.stroke = null;
    if (!differs(id, pattern)) return false;
    const copy = initial(id, pattern) orelse return false;
    for (pattern, 0..) |row, i| @memcpy(row, copy[i * row.len ..][0..row.len]);
    return true;
}

const Look = struct { id: dvui.Id, hovered: bool, ring: bool };

fn paint(rs: dvui.RectScale, props: Props, side: i32, looks: []const Look, idle: bool) void {
    const tokens = theme.current();
    const columns = props.columns();
    const across = side - 1;
    const line = if (props.om.playhead) props.playing() else null;
    var painter: Painter = .init(rs);
    defer painter.finish();
    var ring: ?[2]i32 = null;
    for (props.tracks, props.value, 0..) |track, steps, row| {
        const y: i32 = @as(i32, @intCast(row)) * side;
        for (steps, 0..) |on, column| {
            const look = looks[row * columns + column];
            const x: i32 = @as(i32, @intCast(column)) * side;
            const now = props.step == column;
            const hovered = look.hovered and idle and !props.disabled;
            const border = if (hovered)
                tokens.paper
            else if (now)
                tokens.pink
            else if (on)
                tokens.tone(track.tone)
            else if (column % props.group == 0) tokens.muted else tokens.line;
            const fill = if (on and now)
                tokens.pink
            else if (hovered)
                tokens.panel
            else if (on) tokens.tone(track.tone) else tokens.ink;
            painter.rect(x, y, across, across, fill);
            painter.border(x, y, across, across, 1, border);
            if (look.ring) ring = .{ x, y };
            if (line == column) {
                const middle = x + @divFloor(across, 2);
                painter.rect(middle, y, 1, 1, difference(border));
                painter.rect(middle, y + 1, 1, across - 2, difference(fill));
                painter.rect(middle, y + across - 1, 1, 1, difference(border));
                painter.rect(middle, y + across, 1, 1, difference(tokens.ink));
            }
        }
    }
    if (ring) |corner| {
        painter.border(corner[0] - 1, corner[1] - 1, side + 1, side + 1, 1, tokens.blue);
        // Ink inside the ring keeps it clear of a lit cell.
        painter.border(corner[0] + 1, corner[1] + 1, across - 2, across - 2, 1, tokens.ink);
    }
    if (props.om.lamps) paintLamps(&painter, props, side, line);
}

fn paintLamps(painter: *Painter, props: Props, side: i32, line: ?usize) void {
    const tokens = theme.current();
    const top = @as(i32, @intCast(props.tracks.len)) * side;
    for (0..props.columns()) |column| {
        const on = props.step == column;
        const lamp = if (on) art.lamp_on else art.lamp_off;
        const color = if (on) tokens.green else tokens.muted;
        const x: i32 = @as(i32, @intCast(column)) * side;
        // The playhead passes behind the lamps.
        const middle = x + @divFloor(side - 1, 2);
        if (line == column) painter.rect(middle, top, 1, lamp_padding + lamp_height, difference(tokens.ink));
        const y = top + lamp_padding + @divFloor(lamp_height - @as(i32, lamp.height), 2);
        painter.art(lamp, x + @divFloor(side - lamp.width, 2), y, color);
    }
}

/// The playhead stands out from whatever it crosses.
fn difference(under: dvui.Color) dvui.Color {
    const paper = theme.tone(.paper);
    return .{
        .r = @max(paper.r, under.r) - @min(paper.r, under.r),
        .g = @max(paper.g, under.g) - @min(paper.g, under.g),
        .b = @max(paper.b, under.b) - @min(paper.b, under.b),
    };
}

test "a fast stroke leaves no gaps" {
    var cells: [2][5]bool = @splat(@splat(false));
    const pattern: Pattern = &.{ &cells[0], &cells[1] };
    try std.testing.expect(stroke(pattern, .{ .row = 1, .column = 4 }, .{ .row = 0, .column = 0 }, true));
    try std.testing.expectEqual([5]bool{ true, true, false, false, false }, cells[0]);
    try std.testing.expectEqual([5]bool{ false, false, true, true, true }, cells[1]);
    try std.testing.expect(!stroke(pattern, .{}, .{}, true));
}

test "a pointer outside the grid paints its edge" {
    const at: Cell = .at(.{ .x = 900, .y = -4, .fine = false }, 16, 3, 8);
    try std.testing.expectEqual(Cell{ .row = 0, .column = 7 }, at);
}

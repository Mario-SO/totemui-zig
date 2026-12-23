//! Two values on one plane.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const art = @import("../internal/art.zig");
const binding = @import("../readouts/binding.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../internal/control.zig");
const dim = @import("../internal/dim.zig");
const frames = @import("../internal/frame.zig");
const grid = @import("../readouts/grid.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../internal/layout.zig");
const movement_trail = @import("../readouts/movement_trail.zig");
const part = @import("../internal/part.zig");
const position = @import("../internal/position.zig");
const range = @import("../internal/range.zig");
const Gesture = @import("../internal/gesture.zig").Gesture;
const Painter = @import("../internal/pixels.zig").Painter;

const AxisRange = types.AxisRange;
const Point = types.Point;

pub const Reading = struct {
    label: []const u8,
    value: Point,
    x_range: AxisRange,
    y_range: AxisRange,
    x_label: []const u8,
    y_label: []const u8,
    /// An edit is under way.
    active: bool,
    disabled: bool,
};

pub const AxisLabel = types.Owned(label.Props, &.{"text"});
pub const AxisLabels = struct { x: AxisLabel = .{}, y: AxisLabel = .{} };
pub const GridProps = types.Owned(grid.Props, &.{ "display", "x_range", "y_range", "point", "size" });
pub const TrailProps = types.Owned(movement_trail.Props, &.{ "x_range", "y_range", "size" });

pub const Om = struct {
    axis_labels: types.Part(Reading, AxisLabels) = .off,
    grid: types.Part(Reading, GridProps) = .off,
    /// The value as numbers, below the pad.
    coordinates: types.Part(Reading, GridProps) = .off,
    /// Earlier points. The pad adds its own value at the end.
    trail: types.Part(Reading, TrailProps) = .off,
    binding: types.Part(Reading, binding.Props) = .off,
};

pub const Props = struct {
    label: []const u8,
    /// The pad writes here. Use `totemui.local` when nothing else owns the value.
    value: *Point,
    x_range: AxisRange = position.pad_range,
    /// Up is positive.
    y_range: AxisRange = position.pad_range,
    x_label: []const u8 = "X",
    y_label: []const u8 = "Y",
    /// Double-click, or press Delete, to return here.
    default_value: ?Point = null,
    /// Side of the square in whole pixels.
    size: f64 = position.plot_size,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},

    fn settle(props: Props, point: Point) Point {
        return .{ .x = settleOn(props.x_range, point.x), .y = settleOn(props.y_range, point.y) };
    }

    fn at(props: Props, pixel: Point, side: u31) Point {
        return contract.check("xyPad", position.unproject(pixel, props.x_range, props.y_range, side));
    }

    fn pixelOf(props: Props, point: Point, side: u31) position.Pixel {
        return contract.check("xyPad", position.project(point, props.x_range, props.y_range, side));
    }

    fn read(props: Props, active: bool) Reading {
        return .{
            .label = props.label,
            .value = props.settle(props.value.*),
            .x_range = props.x_range,
            .y_range = props.y_range,
            .x_label = props.x_label,
            .y_label = props.y_label,
            .active = active,
            .disabled = props.disabled,
        };
    }
};

pub const Result = types.Result(Reading, Point);

fn settleOn(axis: AxisRange, number: f64) f64 {
    return contract.check("xyPad", range.setting(number, axis.min, axis.max, axis.step));
}

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    var result: Result = .{ .reading = props.read(false) };
    var frame: frames.Frame(Reading) = .init(src, "XYPad", props.regions, result.reading, frames.outside(opts));
    defer frame.deinit();
    const side = contract.check("xyPad", range.pixels(props.size, 32));

    const name: dvui.Options.LabelOpts = opts.label orelse .{ .text = props.label };
    const stack = layout.column(@src(), .{ .gap = 6 }, .{
        .name = opts.name orelse "Pad",
        .role = opts.role orelse .group,
        .label = name,
    });
    defer stack.deinit();
    const om = props.om;
    if (part.resolve(om.axis_labels, result.reading)) |shown| {
        const row = layout.row(@src(), .{ .gap = 16 }, .{});
        defer row.deinit();
        drawAxisLabel(@src(), shown.x, props.x_label, .blue);
        drawAxisLabel(@src(), shown.y, props.y_label, .pink);
    }
    result = drawControl(@src(), props, side, frames.inside(opts, props.label));
    frame.reading = result.reading;
    if (part.resolve(om.coordinates, result.reading)) |shown| {
        grid.draw(@src(), types.complete(grid.Props, shown, .{
            .display = grid.Display.coordinates,
            .x_range = props.x_range,
            .y_range = props.y_range,
            .point = result.reading.value,
            .size = position.plot_size,
        }), .{});
    }
    if (part.resolve(om.binding, result.reading)) |shown| binding.draw(@src(), shown, .{});
    return result;
}

fn drawAxisLabel(src: std.lang.SourceLocation, shown: AxisLabel, name: []const u8, tone: types.Tone) void {
    var titled = types.complete(label.Props, shown, .{ .text = name });
    titled.tone = shown.tone orelse tone;
    label.draw(src, titled, .{});
}

/// An edit, and what a drag remembers between frames: the plot's corner, which fine drags carry
/// along with the pointer, and where the pointer was.
const Edit = struct {
    gesture: Gesture(Point) = .{},
    origin: Point = .{ .x = 0, .y = 0 },
    last: Point = .{ .x = 0, .y = 0 },

    fn grab(edit: *Edit, value: Point, pointer: controls.Pointer, place: position.Pixel) void {
        edit.gesture.begin(value, .pointer);
        edit.last = .{ .x = pointer.x, .y = pointer.y };
        // With Shift held the handle stays where it is instead of jumping to the pointer.
        edit.origin = if (pointer.fine) .{
            .x = edit.last.x - @as(f64, @floatFromInt(place.x)),
            .y = edit.last.y - @as(f64, @floatFromInt(place.y)),
        } else .{ .x = 0, .y = 0 };
    }

    /// Follow the pointer. Returns its place on the plot, slowed while Shift is held.
    fn follow(edit: *Edit, pointer: controls.Pointer) Point {
        const slip: f64 = if (pointer.fine) 1 - range.fine else 0;
        edit.origin.x += (pointer.x - edit.last.x) * slip;
        edit.origin.y += (pointer.y - edit.last.y) * slip;
        edit.last = .{ .x = pointer.x, .y = pointer.y };
        return .{ .x = pointer.x - edit.origin.x, .y = pointer.y - edit.origin.y };
    }
};

const Axis = enum { x, y };

fn drawControl(src: std.lang.SourceLocation, props: Props, side: u31, opts: dvui.Options) Result {
    const arena = dvui.currentWindow().arena();
    const length: f32 = @floatFromInt(side);
    const box = layout.column(src, .{}, .{
        .name = "Pad surface",
        .min_size_content = .all(length),
        .max_size_content = .{ .w = length, .h = length },
    });
    defer box.deinit();

    // Two sliders share the surface, one for each axis. The vertical one lies on top and takes the
    // pointer; the horizontal one is first in the order of the keyboard.
    var across: controls.Control = undefined;
    var up: controls.Control = undefined;
    const spoken = switch (opts.label.?) {
        .text => |string| string,
        else => props.label,
    };
    const slider: dvui.Options = .{ .role = .slider, .rect = .{ .w = length, .h = length }, .tab_index = opts.tab_index };
    const init: controls.Init = .{ .size = .{}, .disabled = props.disabled, .keys = .{ .travel = true } };
    across.init(@src(), init, slider.override(.{
        .tag = opts.tag,
        .data_out = opts.data_out,
        .label = .{ .text = arena.print("{s} {s}", .{ spoken, props.x_label }) catch spoken },
    }));
    defer across.deinit();
    up.init(@src(), init, slider.override(.{
        .label = .{ .text = arena.print("{s} {s}", .{ spoken, props.y_label }) catch spoken },
    }));
    defer up.deinit();

    const before = props.value.*;
    const edit = dvui.dataGetPtrDefault(null, box.wd.id, "_edit", Edit, .{});
    if (props.disabled) _ = edit.gesture.finish(props.value, true);
    var commit = handle(&up, .y, props, edit, side);
    commit = handle(&across, .x, props, edit, side) orelse commit;
    const reading = props.read(edit.gesture.live() and !props.disabled);
    describe(&across, props.x_range, reading.value.x, .horizontal);
    describe(&up, props.y_range, reading.value.y, .vertical);

    const outer = theme.set(dim.tokens(props.disabled));
    defer _ = theme.set(outer);
    var painter: Painter = .init(box.wd.contentRectScale());
    const clip = dvui.clip(painter.physical(0, 0, length, length));
    defer dvui.clipSet(clip);
    const focus = across.ring() or up.ring();
    const hovered = up.hovered or up.pressed();
    drawSurface(&painter, side, hovered and !focus and !reading.active);
    painter.finish();
    drawParts(props, reading, side);
    drawPoint(&painter, props.pixelOf(reading.value, side), side, .{
        .active = reading.active,
        .focus = focus,
        .hovered = hovered,
    });
    painter.finish();
    return .{ .changed = !std.meta.eql(props.value.*, before), .commit = commit, .reading = reading };
}

fn describe(control: *const controls.Control, axis: AxisRange, number: f64, orientation: types.Orientation) void {
    access.range(&control.wd, .{
        .value = number,
        .min = axis.min,
        .max = axis.max,
        .step = axis.step,
        .orientation = orientation,
        .editable = !control.options.disabled,
    });
}

fn handle(control: *controls.Control, axis: Axis, props: Props, edit: *Edit, side: u31) ?types.Commit(Point) {
    const target = props.value;
    const gesture = &edit.gesture;
    var commit: ?types.Commit(Point) = null;
    while (control.next()) |input| switch (input) {
        .press => |pointer| {
            commit = gesture.finish(target, false) orelse commit;
            const current = props.settle(target.*);
            edit.grab(current, pointer, props.pixelOf(current, side));
            target.* = props.at(edit.follow(pointer), side);
        },
        .drag => |pointer| if (gesture.is(.pointer)) {
            target.* = props.at(edit.follow(pointer), side);
        },
        .release => if (gesture.is(.pointer)) {
            commit = gesture.finish(target, false) orelse commit;
        },
        .cancel => if (gesture.is(.pointer)) {
            _ = gesture.finish(target, true);
        },
        .double_click => commit = restore(props, gesture, .pointer) orelse commit,
        .key => |key| switch (key.code) {
            .escape => if (gesture.edit != null) {
                control.consume();
                _ = gesture.finish(target, true);
            },
            .delete, .backspace => {
                control.consume();
                commit = restore(props, gesture, .keyboard) orelse commit;
            },
            else => if (stride(props, axis, key)) |next| {
                control.consume();
                if (gesture.is(.pointer)) continue;
                const current = props.settle(target.*);
                if (gesture.edit == null) gesture.begin(current, .keyboard);
                target.* = with(props, current, axis, next);
            },
        },
        .key_up => |key| if (gesture.is(.keyboard) and stride(props, axis, key) != null) {
            commit = gesture.finish(target, false) orelse commit;
        },
        // A press moves focus here from the other axis, and that is not the end of the drag.
        .blur => if (axis == .y or gesture.is(.keyboard)) {
            commit = gesture.finish(target, false) orelse commit;
        },
        .text => |string| {
            const typed = std.fmt.parseFloat(f64, string) catch continue;
            if (!std.math.isFinite(typed) or gesture.edit != null) continue;
            const current = props.settle(target.*);
            gesture.begin(current, .text);
            target.* = with(props, current, axis, typed);
            commit = gesture.finish(target, false) orelse commit;
        },
        .wheel, .wheel_end => {},
    };
    return commit;
}

/// Return to the default, as an edit of its own.
fn restore(props: Props, gesture: *Gesture(Point), source: types.Source) ?types.Commit(Point) {
    const default = props.default_value orelse return null;
    if (gesture.edit != null) return null;
    gesture.begin(props.settle(props.value.*), source);
    props.value.* = props.settle(default);
    return gesture.finish(props.value, false);
}

fn with(props: Props, point: Point, axis: Axis, number: f64) Point {
    var next = point;
    switch (axis) {
        .x => next.x = settleOn(props.x_range, number),
        .y => next.y = settleOn(props.y_range, number),
    }
    return next;
}

/// Where a key takes one axis, before it settles on a step.
fn stride(props: Props, axis: Axis, key: dvui.Event.Key) ?f64 {
    if (key.mod.control() or key.mod.command() or key.mod.alt()) return null;
    const travel, const current = switch (axis) {
        .x => .{ props.x_range, settleOn(props.x_range, props.value.x) },
        .y => .{ props.y_range, settleOn(props.y_range, props.value.y) },
    };
    // A page is a tenth of the travel, as on a native slider.
    const page = @max(travel.step, (travel.max - travel.min) / 10);
    return switch (key.code) {
        .left, .down => current - travel.step,
        .right, .up => current + travel.step,
        .page_down => current - page,
        .page_up => current + page,
        .home => travel.min,
        .end => travel.max,
        else => null,
    };
}

fn drawSurface(painter: *Painter, side: i32, lit: bool) void {
    const tokens = theme.current();
    const middle: i32 = @intFromFloat(range.round(@as(f64, @floatFromInt(side)) / 2));
    if (lit) painter.rect(0, 0, side, side, tokens.panel);
    painter.rect(1, middle, side - 2, 1, tokens.line);
    painter.rect(middle, 1, 1, side - 2, tokens.line);
}

fn drawParts(props: Props, reading: Reading, side: u31) void {
    const arena = dvui.currentWindow().arena();
    if (part.resolve(props.om.grid, reading)) |shown| {
        grid.draw(@src(), types.complete(grid.Props, shown, .{
            .display = grid.Display.grid,
            .x_range = props.x_range,
            .y_range = props.y_range,
            .point = reading.value,
            .size = @as(f64, @floatFromInt(side)),
        }), .{});
    }
    if (part.resolve(props.om.trail, reading)) |shown| {
        var trail = types.complete(movement_trail.Props, shown, .{
            .x_range = props.x_range,
            .y_range = props.y_range,
            .size = @as(f64, @floatFromInt(side)),
        });
        trail.points = extended(arena, shown.points, reading.value);
        trail.om.points = shown.om.points orelse false;
        movement_trail.draw(@src(), trail, .{ .rect = .all(0) });
    }
}

/// The trail always ends at the pad's own point.
fn extended(arena: std.mem.Allocator, points: []const Point, current: Point) []const Point {
    if (points.len > 0 and std.meta.eql(points[points.len - 1], current)) return points;
    return std.mem.concat(arena, Point, &.{ points, &.{current} }) catch points;
}

const Look = struct { active: bool, focus: bool, hovered: bool };

fn drawPoint(painter: *Painter, at: position.Pixel, side: i32, look: Look) void {
    const tokens = theme.current();
    const boundary = if (look.active)
        tokens.line
    else if (look.focus)
        tokens.blue
    else if (look.hovered)
        tokens.muted
    else
        tokens.line;
    painter.border(0, 0, side, side, 1, boundary);
    if (look.active) painter.rect(at.x - 4, at.y - 4, 8, 8, tokens.blue);
    painter.rect(at.x - 2, at.y - 2, 4, 4, tokens.paper);
    if (look.active or (look.hovered and !look.focus)) painter.art(art.grip, at.x - 6, at.y - 6, tokens.blue);
}

test "keys move one axis by steps, pages and ends" {
    var point: Point = .{ .x = 12, .y = 5 };
    const props: Props = .{
        .label = "MOVE",
        .value = &point,
        .x_range = .{ .min = -16, .max = 16, .step = 0.5 },
        .y_range = .{ .min = -8, .max = 8, .step = 0.25 },
    };
    const key = struct {
        fn press(code: dvui.enums.Key) dvui.Event.Key {
            return .{ .code = code, .action = .down, .mod = .none };
        }
    };
    try std.testing.expectEqual(11.5, stride(props, .x, key.press(.left)).?);
    try std.testing.expectEqual(5.25, stride(props, .y, key.press(.up)).?);
    try std.testing.expectEqual(Point{ .x = 9, .y = 5 }, with(props, point, .x, stride(props, .x, key.press(.page_down)).?));
    try std.testing.expectEqual(Point{ .x = 12, .y = 8 }, with(props, point, .y, stride(props, .y, key.press(.end)).?));
    try std.testing.expectEqual(null, stride(props, .x, key.press(.a)));
}

test "a trail ends at the pad's own point" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const first: Point = .{ .x = 0, .y = 5 };
    const last: Point = .{ .x = 12, .y = 5 };
    try std.testing.expectEqual(2, extended(arena.allocator(), &.{first}, last).len);
    try std.testing.expectEqual(2, extended(arena.allocator(), &.{ first, last }, last).len);
}

//! A value on an endless turn, shown on a 270° sweep.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const access = @import("../internal/access.zig");
const binding = @import("../readouts/binding.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../internal/control.zig");
const delta = @import("../readouts/delta.zig");
const dim = @import("../internal/dim.zig");
const frames = @import("../internal/frame.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../internal/layout.zig");
const part = @import("../internal/part.zig");
const range = @import("../internal/range.zig");
const value = @import("../readouts/value.zig");
const Gesture = @import("../internal/gesture.zig").Gesture;
const Painter = @import("../internal/pixels.zig").Painter;

pub const Reading = struct {
    label: []const u8,
    value: f64,
    min: f64,
    max: f64,
    step: f64,
    /// Where the value sits along the sweep, from 0 to 1.
    fraction: f64,
    /// An edit is under way.
    active: bool,
    disabled: bool,
};

pub const LabelProps = types.Owned(label.Props, &.{"text"});
pub const ValueProps = types.Owned(value.Props, &.{"value"});
pub const DeltaProps = types.Owned(delta.Props, &.{"current"});

pub const Om = struct {
    label: types.Part(Reading, LabelProps) = .off,
    value: types.Part(Reading, ValueProps) = .off,
    /// A second number, such as the value before modulation.
    secondary_value: union(enum) { off, value: f64, with: value.Props, custom: types.Region(Reading) } = .off,
    /// Both ends of the range.
    limits: types.Part(Reading, ValueProps) = .off,
    step: types.Part(Reading, ValueProps) = .off,
    delta: types.Part(Reading, DeltaProps) = .off,
    binding: types.Part(Reading, binding.Props) = .off,
};

pub const Props = struct {
    label: []const u8,
    /// The encoder writes here. Use `totemui.local` when nothing else owns the value.
    value: *f64,
    min: f64 = 0,
    max: f64 = 100,
    step: f64 = 1,
    /// Pixels of drag, right or up, for each step.
    sensitivity: f64 = 4,
    /// Double-click, or press Delete, to return here.
    default_value: ?f64 = null,
    curve: types.Curve = .linear,
    /// Scroll over the control to change it. This holds the page still, so it is off by default.
    wheel: bool = false,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},

    fn settle(props: Props, number: f64) f64 {
        return contract.check("encoder", range.setting(number, props.min, props.max, props.step));
    }

    fn nudge(props: Props, from: f64, count: f64) f64 {
        return contract.check("encoder", range.nudge(from, count, props.min, props.max, props.step, props.curve));
    }

    fn read(props: Props, active: bool) Reading {
        const current = props.settle(props.value.*);
        return .{
            .label = props.label,
            .value = current,
            .min = props.min,
            .max = props.max,
            .step = props.step,
            .fraction = contract.check("encoder", range.toFraction(current, props.min, props.max, props.curve)),
            .active = active,
            .disabled = props.disabled,
        };
    }
};

pub const Result = types.Result(Reading, f64);

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    contract.require("encoder", std.math.isFinite(props.sensitivity) and props.sensitivity > 0, "requires a positive finite sensitivity");
    var result: Result = .{ .reading = props.read(false) };
    var frame: frames.Frame(Reading) = .init(src, "Encoder", props.regions, result.reading, frames.outside(opts));
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = 6 }, .{});
    defer stack.deinit();

    const om = props.om;
    if (part.resolve(om.label, result.reading)) |shown| {
        label.draw(@src(), types.complete(label.Props, shown, .{ .text = props.label }), .{});
    }
    result = drawControl(@src(), props, frames.inside(opts, props.label));
    const reading = result.reading;
    frame.reading = reading;
    if (part.resolve(om.value, reading)) |shown| {
        const content: value.Content = .{ .number = reading.value };
        value.draw(@src(), types.complete(value.Props, shown, .{ .value = content }), .{});
    }
    switch (om.secondary_value) {
        .off => {},
        .value => |second| value.draw(@src(), .{ .value = .{ .number = second }, .treatment = .plain }, .{}),
        .with => |shown| {
            var second = shown;
            second.treatment = shown.treatment orelse .plain;
            value.draw(@src(), second, .{});
        },
        .custom => |region| region.draw(reading),
    }
    if (part.resolve(om.limits, reading)) |shown| {
        const limits = layout.row(@src(), .{ .gap = 12 }, .{});
        defer limits.deinit();
        drawDetail(@src(), shown, "MIN", props.min);
        drawDetail(@src(), shown, "MAX", props.max);
    }
    if (part.resolve(om.step, reading)) |shown| drawDetail(@src(), shown, "STEP", props.step);
    if (part.resolve(om.delta, reading)) |shown| {
        delta.draw(@src(), types.complete(delta.Props, shown, .{ .current = reading.value }), .{});
    }
    if (part.resolve(om.binding, reading)) |shown| binding.draw(@src(), shown, .{});
    return result;
}

fn drawDetail(src: std.lang.SourceLocation, shown: ValueProps, prefix: []const u8, number: f64) void {
    const content: value.Content = .{ .number = number };
    var detail = types.complete(value.Props, shown, .{ .value = content });
    detail.treatment = shown.treatment orelse .plain;
    if (detail.om.prefix == .off) detail.om.prefix = .{ .text = prefix };
    value.draw(src, detail, .{});
}

const side = 56;

fn drawControl(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    const defaults: dvui.Options = .{ .role = .slider };
    var control: controls.Control = undefined;
    control.init(src, .{
        .size = .all(side),
        .disabled = props.disabled,
        .wheel = props.wheel,
        .keys = .{ .travel = true },
    }, defaults.override(opts));
    defer control.deinit();

    const before = props.value.*;
    const gesture = dvui.dataGetPtrDefault(null, control.wd.id, "_gesture", Gesture(f64), .{});
    // An edit that is cut short by disabling the control never happened.
    if (props.disabled) _ = gesture.finish(props.value, true);
    const commit = handle(&control, props, gesture);
    const reading = props.read(gesture.live() and !props.disabled);
    access.range(&control.wd, .{
        .value = reading.value,
        .min = props.min,
        .max = props.max,
        .step = props.step,
        .editable = !props.disabled,
    });
    paint(&control, reading);
    return .{ .changed = props.value.* != before, .commit = commit, .reading = reading };
}

fn handle(control: *controls.Control, props: Props, gesture: *Gesture(f64)) ?types.Commit(f64) {
    const target = props.value;
    var commit: ?types.Commit(f64) = null;
    while (control.next()) |input| switch (input) {
        .press => |pointer| {
            commit = gesture.finish(target, false) orelse commit;
            // The value turns with the pointer from where it is.
            gesture.grab(props.settle(target.*), turn(pointer), 0, true);
        },
        .drag => |pointer| if (gesture.is(.pointer)) {
            const steps = @trunc(gesture.follow(turn(pointer), pointer.fine) / props.sensitivity);
            target.* = props.nudge(gesture.edit.?.start, steps);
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
            else => if (stride(props, key)) |move| {
                control.consume();
                if (gesture.is(.pointer)) continue;
                if (gesture.is(.wheel)) commit = gesture.finish(target, false) orelse commit;
                if (gesture.edit == null) gesture.begin(props.settle(target.*), .keyboard);
                target.* = switch (move) {
                    .to => |end| end,
                    .by => |count| props.nudge(props.settle(target.*), count),
                };
            },
        },
        .key_up => |key| if (gesture.is(.keyboard) and stride(props, key) != null) {
            commit = gesture.finish(target, false) orelse commit;
        },
        // Losing focus in the middle of a drag cancels it.
        .blur => commit = gesture.finish(target, gesture.is(.pointer)) orelse commit,
        .wheel => |count| if (gesture.edit == null or gesture.is(.wheel)) {
            if (gesture.edit == null) gesture.begin(props.settle(target.*), .wheel);
            target.* = props.nudge(props.settle(target.*), @floatFromInt(count));
        },
        .wheel_end => if (gesture.is(.wheel)) {
            commit = gesture.finish(target, false) orelse commit;
        },
        .text => |string| {
            const typed = std.fmt.parseFloat(f64, string) catch continue;
            if (!std.math.isFinite(typed) or gesture.edit != null) continue;
            gesture.begin(props.settle(target.*), .text);
            target.* = props.settle(typed);
            commit = gesture.finish(target, false) orelse commit;
        },
    };
    return commit;
}

/// Right and up both turn the value up.
fn turn(pointer: controls.Pointer) f64 {
    return pointer.x - pointer.y;
}

/// Return to the default, as an edit of its own.
fn restore(props: Props, gesture: *Gesture(f64), source: types.Source) ?types.Commit(f64) {
    const default = props.default_value orelse return null;
    if (gesture.edit != null) return null;
    gesture.begin(props.settle(props.value.*), source);
    props.value.* = props.settle(default);
    return gesture.finish(props.value, false);
}

const Move = union(enum) { by: f64, to: f64 };

fn stride(props: Props, key: dvui.Event.Key) ?Move {
    if (key.mod.control() or key.mod.command() or key.mod.alt()) return null;
    return switch (key.code) {
        .left, .down => .{ .by = -1 },
        .right, .up => .{ .by = 1 },
        .page_down => .{ .by = -10 },
        .page_up => .{ .by = 10 },
        .home => .{ .to = props.min },
        .end => .{ .to = props.max },
        else => null,
    };
}

/// A round shape as centered rectangles: half of the width, and half of the height.
const Disc = []const [2]i32;
const rim: Disc = &.{ .{ 8, 22 }, .{ 12, 20 }, .{ 16, 18 }, .{ 18, 14 }, .{ 20, 12 }, .{ 22, 8 } };
const cap: Disc = &.{ .{ 8, 20 }, .{ 12, 18 }, .{ 14, 16 }, .{ 18, 12 }, .{ 20, 8 } };
const middle = side / 2;

fn paint(control: *const controls.Control, reading: Reading) void {
    const tokens = dim.tokens(reading.disabled);
    const hot = control.hot() and !reading.active;
    var painter: Painter = .init(control.wd.contentRectScale());
    if (hot) painter.rect(0, 0, side, side, tokens.panel);
    if (!reading.active) control.drawRing(&painter, .pink);

    // A turn in progress sinks by two pixels.
    const y: i32 = if (reading.active) middle + 2 else middle;
    disc(&painter, rim, y, if (reading.active) tokens.pink else if (hot) tokens.paper else tokens.muted);
    disc(&painter, cap, y, if (reading.active) tokens.ink else tokens.panel);
    const tip = tipOf(reading.fraction);
    const reach: i32 = @intCast(@max(@abs(tip[0]), @abs(tip[1])));
    var i: i32 = 1;
    while (i <= reach) : (i += 1) {
        painter.rect(middle - 1 + along(tip[0], i, reach), y - 1 + along(tip[1], i, reach), 2, 2, tokens.pink);
    }
    const color = if (reading.active or hot) tokens.paper else tokens.pink;
    painter.rect(middle - 2 + tip[0], y - 2 + tip[1], 4, 4, color);
    painter.finish();
}

fn disc(painter: *Painter, shape: Disc, y: i32, color: dvui.Color) void {
    for (shape) |half| painter.rect(middle - half[0], y - half[1], 2 * half[0], 2 * half[1], color);
}

/// Where the indicator ends, from the middle of the cap.
fn tipOf(fraction: f64) [2]i32 {
    const angle = (fraction - 0.5) * 1.5 * std.math.pi;
    return .{ @intFromFloat(range.round(19 * @sin(angle))), @intFromFloat(range.round(-19 * @cos(angle))) };
}

/// Block `i` of `reach` on the way to the tip.
fn along(end: i32, i: i32, reach: i32) i32 {
    return @intFromFloat(range.round(@as(f64, @floatFromInt(end * i)) / @as(f64, @floatFromInt(reach))));
}

test "the sweep leaves a quarter open at the bottom" {
    try std.testing.expectEqual([2]i32{ -13, 13 }, tipOf(0));
    try std.testing.expectEqual([2]i32{ 0, -19 }, tipOf(0.5));
    try std.testing.expectEqual([2]i32{ 13, 13 }, tipOf(1));
}

test "the indicator reaches its tip one pixel at a time" {
    try std.testing.expectEqual(-13, along(-13, 13, 13));
    try std.testing.expectEqual(-6, along(-13, 6, 13));
    try std.testing.expectEqual(0, along(0, 7, 19));
}

test "a page is ten steps at any range" {
    var number: f64 = 0;
    const props: Props = .{ .label = "MIX", .value = &number, .max = 1, .step = 0.01 };
    const page: dvui.Event.Key = .{ .code = .page_up, .action = .down, .mod = .none };
    try std.testing.expectEqual(Move{ .by = 10 }, stride(props, page).?);
}

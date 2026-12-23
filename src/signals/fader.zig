//! A value on a straight travel.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const binding = @import("../readouts/binding.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../internal/control.zig");
const delta = @import("../readouts/delta.zig");
const frames = @import("../internal/frame.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../internal/layout.zig");
const meter = @import("../readouts/meter.zig");
const part = @import("../internal/part.zig");
const range = @import("../internal/range.zig");
const scale = @import("../readouts/scale.zig");
const sparkline = @import("../readouts/sparkline.zig");
const value = @import("../readouts/value.zig");
const Gesture = @import("../internal/gesture.zig").Gesture;
const Painter = @import("../internal/pixels.zig").Painter;

pub const Reading = struct {
    label: []const u8,
    value: f64,
    min: f64,
    max: f64,
    step: f64,
    /// Where the value sits along the travel, from 0 to 1.
    fraction: f64,
    orientation: types.Orientation,
    /// An edit is under way.
    active: bool,
    disabled: bool,
};

pub const LabelProps = types.Owned(label.Props, &.{"text"});
pub const ValueProps = types.Owned(value.Props, &.{"value"});
pub const ScaleProps = types.Owned(scale.Props, &.{ "min", "max", "orientation", "curve" });
pub const DeltaProps = types.Owned(delta.Props, &.{"current"});

pub const Om = struct {
    label: types.Part(Reading, LabelProps) = .off,
    value: types.Part(Reading, ValueProps) = .off,
    scale: types.Part(Reading, ScaleProps) = .off,
    /// The level that comes out.
    meter: types.Part(Reading, meter.Props) = .off,
    peak: types.Figure(Reading) = .off,
    delta: types.Part(Reading, DeltaProps) = .off,
    history: types.Part(Reading, sparkline.Props) = .off,
    binding: types.Part(Reading, binding.Props) = .off,
};

pub const Props = struct {
    label: []const u8,
    /// The fader writes here. Use `totemui.local` when nothing else owns the value.
    value: *f64,
    min: f64 = 0,
    max: f64 = 100,
    step: f64 = 1,
    /// Double-click, or press Delete, to return here.
    default_value: ?f64 = null,
    curve: types.Curve = .linear,
    /// Scroll over the control to change it. This holds the page still, so it is off by default.
    wheel: bool = false,
    /// Travel in whole pixels.
    length: f64 = 181,
    disabled: bool = false,
    orientation: types.Orientation = .horizontal,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},

    fn settle(props: Props, number: f64) f64 {
        return contract.check("fader", range.setting(number, props.min, props.max, props.step));
    }

    fn fraction(props: Props, number: f64) f64 {
        return contract.check("fader", range.toFraction(number, props.min, props.max, props.curve));
    }

    fn at(props: Props, place: f64) f64 {
        const inside = std.math.clamp(place, 0, 1);
        return props.settle(contract.check("fader", range.fromFraction(inside, props.min, props.max, props.curve)));
    }

    fn read(props: Props, active: bool) Reading {
        const current = props.settle(props.value.*);
        return .{
            .label = props.label,
            .value = current,
            .min = props.min,
            .max = props.max,
            .step = props.step,
            .fraction = props.fraction(current),
            .orientation = props.orientation,
            .active = active,
            .disabled = props.disabled,
        };
    }
};

pub const Result = types.Result(Reading, f64);

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    var result: Result = .{ .reading = props.read(false) };
    var frame: frames.Frame(Reading) = .init(src, "Fader", props.regions, result.reading, frames.outside(opts));
    defer frame.deinit();
    const vertical = props.orientation == .vertical;
    const rail = contract.check("fader", range.pixels(props.length, 24));
    const length: f32 = @floatFromInt(rail);

    // Horizontal parts wrap within the length of the rail.
    const stack = if (vertical)
        layout.column(@src(), .{ .gap = 6 }, .{})
    else
        layout.row(@src(), .{ .wrap = true, .gap = 12, .line_gap = 6 }, .{
            .min_size_content = .{ .w = length },
            .max_size_content = .width(length),
        });
    defer stack.deinit();

    const om = props.om;
    if (part.resolve(om.label, result.reading)) |shown| {
        label.draw(@src(), types.complete(label.Props, shown, .{ .text = props.label }), .{});
    }
    if (part.resolve(om.value, result.reading)) |shown| {
        const content: value.Content = .{ .number = result.reading.value };
        value.draw(@src(), types.complete(value.Props, shown, .{ .value = content }), .{});
    }
    if (part.resolve(om.binding, result.reading)) |shown| binding.draw(@src(), shown, .{});
    {
        const group = if (vertical) layout.row(@src(), .{ .gap = 2 }, .{}) else layout.column(@src(), .{ .gap = 2 }, .{});
        defer group.deinit();
        result = drawControl(@src(), props, rail, frames.inside(opts, props.label));
        frame.reading = result.reading;
        if (part.resolve(om.scale, result.reading)) |shown| {
            var scaled = types.complete(scale.Props, shown, .{
                .min = props.min,
                .max = props.max,
                .orientation = props.orientation,
                .curve = props.curve,
            });
            if (scaled.length == null) scaled.length = props.length;
            scale.draw(@src(), scaled, .{});
        }
    }
    const reading = result.reading;
    if (part.resolve(om.history, reading)) |shown| {
        var history = shown;
        if (history.width == null and !vertical) history.width = length - 16;
        if (history.om.latest == null) history.om.latest = .off;
        sparkline.draw(@src(), history, .{});
    }
    if (part.resolve(om.meter, reading)) |shown| {
        const output = layout.column(@src(), .{ .gap = 4 }, .{});
        defer output.deinit();
        label.draw(@src(), .{ .text = "OUT", .tone = .muted }, .{});
        var level = shown;
        if (level.length == null and !vertical) level.length = length;
        if (level.om.scale == null) level.om.scale = .off;
        meter.draw(@src(), level, .{});
    }
    switch (om.peak) {
        .off => {},
        .value => |peak| value.draw(@src(), .{
            .value = .{ .number = peak },
            .treatment = .plain,
            .om = .{ .prefix = .{ .text = "PEAK" }, .unit = unitOf(om.value) },
        }, .{}),
        .custom => |region| region.draw(reading),
    }
    if (part.resolve(om.delta, reading)) |shown| {
        delta.draw(@src(), types.complete(delta.Props, shown, .{ .current = reading.value }), .{});
    }
    return result;
}

/// The peak reads in the same unit as the value, if that is plain text.
fn unitOf(shown: @FieldType(Om, "value")) @FieldType(value.Om, "unit") {
    if (shown == .with and shown.with.om.unit == .text) return shown.with.om.unit;
    return .off;
}

const breadth = 20;
/// The handle is 15px across, centered on the value's pixel.
const reach = 7;

fn drawControl(src: std.lang.SourceLocation, props: Props, rail: i32, opts: dvui.Options) Result {
    const vertical = props.orientation == .vertical;
    const length: f32 = @floatFromInt(rail);
    const defaults: dvui.Options = .{ .role = .slider };
    var control: controls.Control = undefined;
    control.init(src, .{
        .size = if (vertical) .{ .w = breadth, .h = length } else .{ .w = length, .h = breadth },
        .disabled = props.disabled,
        .wheel = props.wheel,
        .keys = .{ .travel = true },
    }, defaults.override(opts));
    defer control.deinit();

    const before = props.value.*;
    const gesture = dvui.dataGetPtrDefault(null, control.wd.id, "_gesture", Gesture(f64), .{});
    const commit = handle(&control, props, gesture, rail);
    const reading = props.read(gesture.live() and !props.disabled);
    access.range(&control.wd, .{
        .value = reading.value,
        .min = props.min,
        .max = props.max,
        .step = props.step,
        .orientation = props.orientation,
        .editable = !props.disabled,
    });
    paint(&control, reading, rail);
    return .{ .changed = props.value.* != before, .commit = commit, .reading = reading };
}

fn handle(control: *controls.Control, props: Props, gesture: *Gesture(f64), rail: i32) ?types.Commit(f64) {
    const target = props.value;
    const travel: f64 = @floatFromInt(rail - 1);
    var commit: ?types.Commit(f64) = null;
    while (control.next()) |input| switch (input) {
        .press => |pointer| {
            commit = gesture.finish(target, false) orelse commit;
            const current = props.settle(target.*);
            const pixel = along(pointer, props.orientation, rail);
            gesture.grab(current, pixel, props.fraction(current) * travel, pointer.fine);
            target.* = props.at(gesture.follow(pixel, pointer.fine) / travel);
        },
        .drag => |pointer| if (gesture.is(.pointer) and gesture.live()) {
            const pixel = along(pointer, props.orientation, rail);
            target.* = props.at(gesture.follow(pixel, pointer.fine) / travel);
        },
        .release => if (gesture.is(.pointer)) {
            commit = gesture.finish(target, false) orelse commit;
        },
        .cancel => _ = gesture.finish(target, true),
        .double_click => commit = restore(props, gesture, .pointer) orelse commit,
        .key => |key| switch (key.code) {
            .escape => if (gesture.edit) |*edit| {
                control.consume();
                target.* = edit.start;
                edit.cancelled = true;
            },
            .delete, .backspace => {
                control.consume();
                commit = restore(props, gesture, .keyboard) orelse commit;
            },
            else => if (stride(props, key)) |move| {
                control.consume();
                if (gesture.is(.pointer) or (gesture.edit != null and !gesture.live())) continue;
                if (gesture.is(.wheel)) commit = gesture.finish(target, false) orelse commit;
                if (gesture.edit == null) gesture.begin(props.settle(target.*), .keyboard);
                target.* = switch (move) {
                    .to => |end| end,
                    .by => |count| nudge(props, count),
                };
            },
        },
        .key_up => |key| if (gesture.is(.keyboard) and stride(props, key) != null) {
            commit = gesture.finish(target, false) orelse commit;
        },
        .blur => commit = gesture.finish(target, false) orelse commit,
        .wheel => |count| if (gesture.edit == null or gesture.is(.wheel)) {
            if (gesture.edit == null) gesture.begin(props.settle(target.*), .wheel);
            target.* = nudge(props, @floatFromInt(count));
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

/// Return to the default, as an edit of its own.
fn restore(props: Props, gesture: *Gesture(f64), source: types.Source) ?types.Commit(f64) {
    const default = props.default_value orelse return null;
    if (gesture.edit != null) return null;
    gesture.begin(props.settle(props.value.*), source);
    props.value.* = props.settle(default);
    return gesture.finish(props.value, false);
}

fn nudge(props: Props, count: f64) f64 {
    const current = props.settle(props.value.*);
    return contract.check("fader", range.nudge(current, count, props.min, props.max, props.step, props.curve));
}

const Move = union(enum) { by: f64, to: f64 };

fn stride(props: Props, key: dvui.Event.Key) ?Move {
    if (key.mod.control() or key.mod.command() or key.mod.alt()) return null;
    // A page is a tenth of the travel.
    const page: f64 = switch (props.curve) {
        .linear => @max(1, range.round((props.max - props.min) / props.step / 10)),
        .log => 10,
    };
    return switch (key.code) {
        .left, .down => .{ .by = -1 },
        .right, .up => .{ .by = 1 },
        .page_down => .{ .by = -page },
        .page_up => .{ .by = page },
        .home => .{ .to = props.min },
        .end => .{ .to = props.max },
        else => null,
    };
}

/// Pixels from the low end of the travel to the middle of the pointer's pixel.
fn along(pointer: controls.Pointer, orientation: types.Orientation, rail: i32) f64 {
    return switch (orientation) {
        .horizontal => pointer.x - 0.5,
        .vertical => @as(f64, @floatFromInt(rail)) - 0.5 - pointer.y,
    };
}

fn paint(control: *const controls.Control, reading: Reading, rail: i32) void {
    const tokens = theme.current();
    const vertical = reading.orientation == .vertical;
    const hot = control.hot() and !reading.active;
    const color = if (hot) tokens.paper else tokens.muted;
    const offset: i32 = @intFromFloat(range.round(@as(f64, @floatFromInt(rail - 1)) * reading.fraction));

    const alpha = dvui.alpha(if (reading.disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);
    var painter: Painter = .init(control.wd.contentRectScale());
    if (hot) {
        const size = control.wd.contentRect().size();
        painter.rect(0, 0, size.w, size.h, tokens.panel);
    }
    if (!reading.active) control.drawRing(&painter, .pink);

    // The rail stops short of the handle on both sides, and has a cap at each end.
    const before = @max(0, offset - reach);
    const after = @min(rail, offset + reach + 1);
    if (vertical) {
        painter.rect(10, rail - before, 1, before, color);
        painter.rect(10, 0, 1, rail - after, color);
        if (before > 0) painter.rect(8, rail - 1, 5, 1, color);
        if (after < rail) painter.rect(8, 0, 5, 1, color);
    } else {
        painter.rect(0, 10, before, 1, color);
        painter.rect(after, 10, rail - after, 1, color);
        if (before > 0) painter.rect(0, 8, 1, 5, color);
        if (after < rail) painter.rect(rail - 1, 8, 1, 5, color);
    }

    const x: i32, const y: i32 = if (vertical) .{ 10, rail - 1 - offset } else .{ offset, 10 };
    if (vertical) painter.rect(x, y - reach, 1, 15, color) else painter.rect(x - reach, y, 15, 1, color);
    // The diamond grows by a pixel under the pointer, and fills while it moves.
    const grown: i32 = @intFromBool(hot);
    diamond(&painter, x, y, 6 + grown, if (reading.active) tokens.paper else tokens.pink);
    if (!reading.active) {
        diamond(&painter, x, y, 3 + grown, tokens.ink);
        if (vertical) painter.rect(x - 1, y, 3, 1, tokens.pink) else painter.rect(x, y - 1, 1, 3, tokens.pink);
    }
    painter.finish();
}

fn diamond(painter: *Painter, x: i32, y: i32, radius: i32, color: dvui.Color) void {
    var row = -radius;
    while (row <= radius) : (row += 1) {
        const half = radius - @as(i32, @intCast(@abs(row)));
        painter.rect(x - half, y + row, 2 * half + 1, 1, color);
    }
}

test "keys move by steps, pages and ends" {
    var number: f64 = 50;
    const props: Props = .{ .label = "GAIN", .value = &number };
    const key = struct {
        fn press(code: dvui.enums.Key) dvui.Event.Key {
            return .{ .code = code, .action = .down, .mod = .none };
        }
    };
    try std.testing.expectEqual(Move{ .by = 1 }, stride(props, key.press(.up)).?);
    try std.testing.expectEqual(Move{ .by = -10 }, stride(props, key.press(.page_down)).?);
    try std.testing.expectEqual(Move{ .to = 100 }, stride(props, key.press(.end)).?);
    try std.testing.expectEqual(null, stride(props, key.press(.a)));
}

test "both ends of the travel are under the pointer's pixel" {
    const first: controls.Pointer = .{ .x = 0.5, .y = 180.5, .fine = false };
    try std.testing.expectEqual(0, along(first, .horizontal, 181));
    try std.testing.expectEqual(0, along(first, .vertical, 181));
}

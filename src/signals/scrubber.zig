//! A place in a recording, on a rail with markers and what is buffered.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const binding = @import("../readouts/binding.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../kit/control.zig");
const dim = @import("../internal/dim.zig");
const event_lanes = @import("../readouts/event_lanes.zig");
const frames = @import("../internal/frame.zig");
const gestures = @import("../internal/gesture.zig");
const keys = @import("../internal/keys.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../kit/layout.zig");
const marker = @import("../readouts/marker.zig");
const part = @import("../internal/part.zig");
const playhead = @import("../readouts/playhead.zig");
const range = @import("../internal/range.zig");
const scale = @import("../readouts/scale.zig");
const time = @import("../readouts/time.zig");
const timeline = @import("../internal/timeline.zig");
const value = @import("../readouts/value.zig");
const Painter = @import("../kit/pixels.zig").Painter;

pub const Marker = struct { time: f64, shape: marker.Shape, tone: ?types.Tone = null };

pub const Reading = struct {
    label: []const u8,
    value: f64,
    duration: f64,
    step: f64,
    /// Where the value sits in the recording, from 0 to 1.
    fraction: f64,
    /// An edit is under way.
    active: bool,
    disabled: bool,
};

pub const LabelProps = types.Owned(label.Props, &.{"text"});
pub const TimeProps = types.Owned(time.Props, &.{"value"});
pub const ScaleProps = types.Owned(scale.Props, &.{ "min", "max", "orientation" });

pub const Om = struct {
    label: types.Part(Reading, LabelProps) = .off,
    timecode: types.Part(Reading, TimeProps) = .off,
    markers: types.Part(Reading, []const Marker) = .off,
    buffered_range: types.Part(Reading, types.Interval) = .off,
    scale: types.Part(Reading, ScaleProps) = .off,
    binding: types.Part(Reading, binding.Props) = .off,
};

pub const Props = struct {
    label: []const u8,
    /// Seconds. The scrubber writes here. Use `totemui.local` when nothing else owns the value.
    value: *f64,
    duration: f64,
    step: f64 = 1,
    /// Travel in whole pixels.
    length: f64 = 181,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},

    fn settle(props: Props, number: f64) f64 {
        return contract.check("scrubber", range.setting(number, 0, props.duration, props.step));
    }

    fn pixel(props: Props, seconds: f64, rail: u31) i32 {
        return contract.check("scrubber", timeline.timePixel(seconds, .{ .start = 0, .end = props.duration }, rail));
    }

    fn read(props: Props, active: bool) Reading {
        const current = props.settle(props.value.*);
        return .{
            .label = props.label,
            .value = current,
            .duration = props.duration,
            .step = props.step,
            .fraction = current / props.duration,
            .active = active,
            .disabled = props.disabled,
        };
    }
};

pub const Result = types.Result(Reading, f64);

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    var result: Result = .{ .reading = props.read(false) };
    var frame: frames.Frame(Reading) = .init(src, "Scrubber", props.regions, result.reading, frames.outside(opts));
    defer frame.deinit();
    const rail = contract.check("scrubber", range.pixels(props.length, 24));
    const length: f32 = @floatFromInt(rail);

    // Everything wraps within the length of the rail.
    const stack = layout.row(@src(), .{ .wrap = true, .gap = 12, .line_gap = 6 }, .{
        .min_size_content = .{ .w = length },
        .max_size_content = .width(length),
    });
    defer stack.deinit();

    const om = props.om;
    if (part.resolve(om.label, result.reading)) |shown| {
        label.draw(@src(), types.complete(label.Props, shown, .{ .text = props.label }), .{});
    }
    if (part.resolve(om.timecode, result.reading)) |shown| {
        const input: time.Input = .{ .elapsed = result.reading.value };
        time.draw(@src(), types.complete(time.Props, shown, .{ .value = input }), .{});
    }
    {
        const group = layout.column(@src(), .{ .gap = 2 }, .{});
        defer group.deinit();
        result = drawControl(@src(), props, rail, frames.inside(opts, props.label));
        frame.reading = result.reading;
        if (part.resolve(om.scale, result.reading)) |shown| {
            var scaled = types.complete(scale.Props, shown, .{
                .min = 0,
                .max = props.duration,
                .orientation = types.Orientation.horizontal,
            });
            if (scaled.length == null) scaled.length = props.length;
            Seconds.last = props.duration;
            if (scaled.format == null) scaled.format = Seconds.text;
            scale.draw(@src(), scaled, .{});
        }
    }
    if (om.buffered_range == .with) value.draw(@src(), .{
        .value = .{ .number = om.buffered_range.with.end },
        .treatment = .accent,
        .om = .{ .prefix = .{ .text = "BUF" }, .unit = .{ .text = "s" } },
    }, .{});
    if (part.resolve(om.binding, result.reading)) |shown| binding.draw(@src(), shown, .{});
    return result;
}

/// Only the last number of the scale has a unit. A format is a plain function, so the duration
/// waits here from just before the scale draws.
const Seconds = struct {
    threadlocal var last: f64 = 0;

    fn text(arena: std.mem.Allocator, number: f64) std.mem.Allocator.Error![]const u8 {
        return arena.print("{d}{s}", .{ number, if (number == last) "s" else "" });
    }
};

/// A drag goes where the pointer is, so there is nothing to remember.
const Gesture = gestures.Gesture(f64, void);

const height = 20;
/// The row of the rail, which markers center on.
const middle = 10;

fn drawControl(src: std.lang.SourceLocation, props: Props, rail: u31, opts: dvui.Options) Result {
    const size: dvui.Size = .{ .w = @floatFromInt(rail), .h = height };
    // Custom markers and buffers draw into this lane, on top of the control.
    const lane = layout.row(src, .{}, .{ .min_size_content = size });
    defer lane.deinit();
    const defaults: dvui.Options = .{ .role = .slider, .rect = .{ .w = size.w, .h = size.h } };
    var control: controls.Control = undefined;
    control.init(@src(), .{ .size = size, .disabled = props.disabled, .keys = .{ .travel = true } }, defaults.override(opts));
    defer control.deinit();

    const before = props.value.*;
    const gesture = dvui.dataGetPtrDefault(null, control.wd.id, "_gesture", Gesture, .{});
    // An edit that is cut short by disabling the control never happened.
    if (props.disabled) _ = gesture.finish(props.value, true);
    const commit = handle(&control, props, gesture, rail);
    const reading = props.read(gesture.live() and !props.disabled);
    access.range(&control.wd, .{
        .value = reading.value,
        .min = 0,
        .max = props.duration,
        .step = props.step,
        .editable = !props.disabled,
    });
    access.valueText(&control.wd, dvui.currentWindow().arena().print("{d} of {d} seconds", .{
        reading.value, props.duration,
    }) catch "");
    paint(&control, props, reading, rail);
    return .{ .changed = props.value.* != before, .commit = commit, .reading = reading };
}

fn handle(control: *controls.Control, props: Props, gesture: *Gesture, rail: u31) ?types.Commit(f64) {
    const target = props.value;
    var commit: ?types.Commit(f64) = null;
    while (control.next()) |input| switch (input) {
        .press => |pointer| {
            commit = gesture.finish(target, false) orelse commit;
            gesture.begin(props.settle(target.*), .pointer, {});
            target.* = at(props, pointer.x, rail);
        },
        .drag => |pointer| if (gesture.dragging() != null) {
            target.* = at(props, pointer.x, rail);
        },
        .release => if (gesture.is(.pointer)) {
            commit = gesture.finish(target, false) orelse commit;
        },
        .cancel => _ = gesture.finish(target, true),
        .key => |key| if (key.code == .escape) {
            if (gesture.abandon(target)) control.consume();
        } else if (keys.slide(key, keys.pageOf(0, props.duration, props.step))) |move| {
            control.consume();
            if (gesture.is(.pointer) or (gesture.edit != null and !gesture.live())) continue;
            const current = props.settle(target.*);
            if (gesture.edit == null) gesture.begin(current, .keyboard, {});
            target.* = contract.check("scrubber", move.from(current, 0, props.duration, props.step, .linear));
        },
        .key_up => |key| if (gesture.is(.keyboard) and keys.slide(key, 1) != null) {
            commit = gesture.finish(target, false) orelse commit;
        },
        .blur => commit = gesture.finish(target, false) orelse commit,
        .text => |string| {
            const typed = std.fmt.parseFloat(f64, string) catch continue;
            if (!std.math.isFinite(typed)) continue;
            commit = gesture.set(target, props.settle(target.*), props.settle(typed), .text) orelse commit;
        },
        .double_click, .wheel, .wheel_end => {},
    };
    return commit;
}

/// The time under the middle of the pointer's pixel.
fn at(props: Props, x: f32, rail: u31) f64 {
    return props.settle(props.duration * (x - 0.5) / @as(f64, @floatFromInt(rail - 1)));
}

fn paint(control: *const controls.Control, props: Props, reading: Reading, rail: u31) void {
    const outer = theme.set(dim.tokens(reading.disabled));
    defer _ = theme.set(outer);
    const tokens = theme.current();
    const hot = control.hot() and !reading.active;
    const color = if (hot) tokens.paper else tokens.muted;
    const offset = props.pixel(reading.value, rail);
    const rs = control.wd.contentRectScale();
    const clip = dvui.clip(rs.r);
    defer dvui.clipSet(clip);
    var painter: Painter = .init(rs);
    // Runs before the clip is restored.
    defer painter.finish();

    if (hot) painter.rect(0, 0, rail, height, tokens.panel);
    if (!reading.active) control.drawRing(&painter, .blue);
    painter.rect(0, middle, rail, 1, color);
    painter.rect(0, middle - 2, 1, 5, color);
    painter.rect(rail - 1, middle - 2, 1, 5, color);

    if (props.om.buffered_range == .custom) painter.finish();
    if (custom(@src(), props.om.buffered_range, reading)) |buffer| {
        const start = props.pixel(buffer.start, rail);
        const end = props.pixel(buffer.end, rail);
        painter.rect(start, 15, end - start, 1, tokens.blue);
        painter.rect(end, 14, 1, 3, tokens.blue);
    }
    if (props.om.markers == .custom) painter.finish();
    if (custom(@src(), props.om.markers, reading)) |markers| for (markers) |shown| {
        if (shown.time < 0 or shown.time > props.duration) continue;
        event_lanes.paintEvent(&painter, shown.shape, shown.tone, props.pixel(shown.time, rail), middle);
    };

    playhead.paintWake(&painter, offset, height);
    playhead.paintCursor(&painter, offset, height);
    if (hot) painter.rect(offset - 3, 0, 7, 3, tokens.paper);
    if (reading.active) {
        painter.rect(offset - 4, 0, 9, 3, tokens.blue);
        painter.rect(offset, 3, 1, height - 3, tokens.blue);
    }
}

/// A part of the lane. A custom one draws itself across the whole of it.
fn custom(src: std.lang.SourceLocation, shown: anytype, reading: Reading) ?@TypeOf(shown).Configured {
    if (shown != .custom) return part.resolve(shown, reading);
    const block = layout.row(src, .{}, .{ .rect = .{} });
    defer block.deinit();
    shown.custom.draw(reading);
    return null;
}

test "both ends of the recording are under the pointer's pixel" {
    var number: f64 = 0;
    const props: Props = .{ .label = "SEEK", .value = &number, .duration = 60 };
    try std.testing.expectEqual(0, at(props, 0.5, 181));
    try std.testing.expectEqual(30, at(props, 90.5, 181));
    try std.testing.expectEqual(60, at(props, 180.5, 181));
    try std.testing.expectEqual(60, at(props, 900, 181));
}

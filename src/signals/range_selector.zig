//! A start and an end on one rail.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const binding = @import("../readouts/binding.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../internal/control.zig");
const dim = @import("../internal/dim.zig");
const frames = @import("../internal/frame.zig");
const keys = @import("../internal/keys.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../internal/layout.zig");
const part = @import("../internal/part.zig");
const plot = @import("../internal/plot.zig");
const range = @import("../internal/range.zig");
const scale = @import("../readouts/scale.zig");
const sparkline = @import("../readouts/sparkline.zig");
const timeline = @import("../internal/timeline.zig");
const value = @import("../readouts/value.zig");
const Painter = @import("../internal/pixels.zig").Painter;

const Interval = types.Interval;

pub const Reading = struct {
    label: []const u8,
    value: Interval,
    min: f64,
    max: f64,
    step: f64,
    min_span: f64,
    /// The distance between the two ends.
    span: f64,
    /// An edit is under way.
    active: bool,
    disabled: bool,
};

pub const LabelProps = types.Owned(label.Props, &.{"text"});
pub const ScaleProps = types.Owned(scale.Props, &.{ "min", "max", "orientation" });
pub const SpanProps = Captioned(.{ .value = .{ .number = 0 }, .om = .{
    .prefix = .{ .text = "SPAN" },
    .unit = .{ .text = "s" },
} });
pub const Endpoints = struct { start: Endpoint("IN") = .{}, end: Endpoint("OUT") = .{} };

/// Every default suits seconds. Give your own `format` for another unit.
fn Endpoint(comptime prefix: []const u8) type {
    return Captioned(.{
        .value = .{ .number = 0 },
        .treatment = .plain,
        .format = timestamp,
        .om = .{ .prefix = .{ .text = prefix } },
    });
}

/// The props of a value that the selector fills in, with defaults of its own.
fn Captioned(comptime defaults: value.Props) type {
    return struct {
        format: ?value.Format = defaults.format,
        treatment: ?value.Treatment = defaults.treatment,
        om: value.Om = defaults.om,
        regions: types.Regions(value.Reading) = .{},
    };
}

pub const Om = struct {
    label: types.Part(Reading, LabelProps) = .off,
    endpoints: types.Part(Reading, Endpoints) = .off,
    span: types.Part(Reading, SpanProps) = .off,
    scale: types.Part(Reading, ScaleProps) = .off,
    /// How often values fall on each part of the travel.
    distribution: types.Part(Reading, sparkline.Props) = .off,
    binding: types.Part(Reading, binding.Props) = .off,
};

pub const Props = struct {
    label: []const u8,
    /// The selector writes here. Use `totemui.local` when nothing else owns the value.
    value: *Interval,
    min: f64 = 0,
    max: f64 = 100,
    step: f64 = 1,
    /// The ends never come closer than this.
    min_span: f64 = 0,
    /// Travel in whole pixels.
    length: f64 = 181,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},

    fn snap(props: Props, number: f64) f64 {
        return contract.check("range_selector", range.setting(number, props.min, props.max, props.step));
    }

    /// The least span in whole steps.
    fn gap(props: Props) f64 {
        return @ceil(range.precise(props.min_span / props.step)) * props.step;
    }

    fn settle(props: Props, interval: Interval) Interval {
        const start = @min(props.snap(interval.start), props.snap(props.max - props.gap()));
        return .{ .start = start, .end = @max(props.snap(interval.end), props.snap(start + props.gap())) };
    }

    /// Where a thumb can go without passing the other one.
    fn travel(props: Props, current: Interval, thumb: Thumb) Interval {
        return switch (thumb) {
            .start => .{ .start = props.min, .end = props.snap(current.end - props.gap()) },
            .end => .{ .start = props.snap(current.start + props.gap()), .end = props.max },
        };
    }

    fn change(props: Props, thumb: Thumb, next: f64) void {
        var current = props.settle(props.value.*);
        const room = props.travel(current, thumb);
        const settled = std.math.clamp(props.snap(next), room.start, room.end);
        switch (thumb) {
            .start => current.start = settled,
            .end => current.end = settled,
        }
        props.value.* = current;
    }

    fn pixel(props: Props, number: f64, rail: u31) i32 {
        return contract.check("range_selector", timeline.timePixel(number, .{ .start = props.min, .end = props.max }, rail));
    }

    /// The unrounded value under the middle of the pointer's pixel.
    fn under(props: Props, x: f32, rail: u31) f64 {
        return props.min + (x - 0.5) / @as(f64, @floatFromInt(rail - 1)) * (props.max - props.min);
    }

    fn read(props: Props, active: bool) Reading {
        const current = props.settle(props.value.*);
        return .{
            .label = props.label,
            .value = current,
            .min = props.min,
            .max = props.max,
            .step = props.step,
            .min_span = props.min_span,
            .span = range.precise(current.end - current.start),
            .active = active,
            .disabled = props.disabled,
        };
    }
};

pub const Result = types.Result(Reading, Interval);

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    contract.require("range_selector", props.min_span >= 0 and props.min_span <= props.max - props.min, "expected 0 <= min_span <= max - min");
    var result: Result = .{ .reading = props.read(false) };
    var frame: frames.Frame(Reading) = .init(src, "RangeSelector", props.regions, result.reading, frames.outside(opts));
    defer frame.deinit();
    const rail = contract.check("range_selector", range.pixels(props.length, 24));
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
    if (part.resolve(om.span, result.reading)) |shown| {
        const span: value.Content = .{ .number = result.reading.span };
        value.draw(@src(), types.complete(value.Props, shown, .{ .value = span }), .{});
    }
    {
        const track = layout.column(@src(), .{ .gap = 2 }, .{});
        defer track.deinit();
        result = drawControl(@src(), props, rail, frames.inside(opts, props.label));
        frame.reading = result.reading;
        if (part.resolve(om.scale, result.reading)) |shown| {
            var scaled = types.complete(scale.Props, shown, .{
                .min = props.min,
                .max = props.max,
                .orientation = types.Orientation.horizontal,
            });
            if (scaled.length == null) scaled.length = props.length;
            scale.draw(@src(), scaled, .{});
        }
    }
    if (part.resolve(om.endpoints, result.reading)) |shown| {
        const start: value.Content = .{ .number = result.reading.value.start };
        const end: value.Content = .{ .number = result.reading.value.end };
        value.draw(@src(), types.complete(value.Props, shown.start, .{ .value = start }), .{});
        value.draw(@src(), types.complete(value.Props, shown.end, .{ .value = end }), .{});
    }
    if (part.resolve(om.distribution, result.reading)) |shown| {
        var bars = shown;
        if (bars.plot == null) bars.plot = .bars;
        if (bars.width == null) bars.width = length - 16;
        if (bars.om.latest == null) bars.om.latest = .off;
        sparkline.draw(@src(), bars, .{});
    }
    if (part.resolve(om.binding, result.reading)) |shown| binding.draw(@src(), shown, .{});
    return result;
}

fn timestamp(arena: std.mem.Allocator, number: f64) std.mem.Allocator.Error![]const u8 {
    const elapsed = timeline.durationText(arena, number) catch |err| switch (err) {
        error.OutOfMemory => |e| return e,
        else => return "--",
    };
    return if (number < 0) arena.print("-{s}", .{elapsed}) else elapsed;
}

const Thumb = enum { start, end };

const Gesture = struct {
    initial: Interval,
    thumb: Thumb,
    source: types.Source,
    /// Both ends are at the pointer, so the first movement picks one.
    coincident: bool = false,
};

const State = struct {
    gesture: ?Gesture = null,

    fn is(state: *const State, source: types.Source) bool {
        return if (state.gesture) |gesture| gesture.source == source else false;
    }

    fn finish(state: *State, props: Props, cancel: bool) ?types.Commit(Interval) {
        const gesture = state.gesture orelse return null;
        state.gesture = null;
        if (cancel) {
            props.value.* = gesture.initial;
            return null;
        }
        const settled = props.settle(props.value.*);
        if (std.meta.eql(settled, gesture.initial)) return null;
        return .{ .value = settled, .source = gesture.source };
    }
};

const height = 20;

fn drawControl(src: std.lang.SourceLocation, props: Props, rail: u31, opts: dvui.Options) Result {
    const size: dvui.Size = .{ .w = @floatFromInt(rail), .h = height };
    const name = opts.label.?;
    const group = layout.row(src, .{}, .{ .role = .group, .label = name, .min_size_content = size });
    defer group.deinit();
    var surface: controls.Control = undefined;
    surface.init(@src(), .{ .size = size, .disabled = props.disabled, .keys = .{ .travel = true } }, plot.cover(size, opts));
    defer surface.deinit();

    const before = props.value.*;
    const state = dvui.dataGetPtrDefault(null, surface.wd.id, "_range", State, .{});
    var commit: ?types.Commit(Interval) = null;
    // The focus moves to the thumb that the pointer took. It starts out on the first one.
    var target: Thumb = .start;
    while (surface.next()) |input| switch (input) {
        .press => |pointer| {
            commit = state.finish(props, false) orelse commit;
            const next = props.under(pointer.x, rail);
            const initial = props.settle(props.value.*);
            target = if (next <= (initial.start + initial.end) / 2) .start else .end;
            state.gesture = .{
                .initial = initial,
                .thumb = target,
                .source = .pointer,
                .coincident = initial.start == initial.end and props.snap(next) == initial.start,
            };
            props.change(target, next);
        },
        .drag => |pointer| if (state.is(.pointer)) {
            const gesture = &state.gesture.?;
            const next = props.under(pointer.x, rail);
            if (gesture.coincident) {
                const start = props.settle(props.value.*).start;
                if (props.snap(next) == start) continue;
                gesture.thumb = if (next < start) .start else .end;
                gesture.coincident = false;
                dvui.focusWidget(surface.wd.id, null, null);
            }
            target = gesture.thumb;
            props.change(target, next);
        },
        .release => if (state.is(.pointer)) {
            commit = state.finish(props, false) orelse commit;
        },
        .cancel => if (state.is(.pointer)) {
            _ = state.finish(props, true);
        },
        else => {},
    };

    var ring = false;
    for (std.enums.values(Thumb)) |thumb| {
        var control: controls.Control = undefined;
        const word = dvui.currentWindow().arena().print("{s} {t}", .{ name.text, thumb }) catch @tagName(thumb);
        control.init(@src(), .{ .size = size, .disabled = props.disabled, .keys = .{ .travel = true } }, .{
            .id_extra = @backingInt(thumb),
            .role = .slider,
            .label = .{ .text = word },
            .tab_index = opts.tab_index,
            .rect = .{ .w = size.w, .h = size.h },
        });
        defer control.deinit();
        if (thumb == target) plot.handOver(&surface, &control);
        commit = handle(&control, props, state, thumb) orelse commit;
        ring = ring or control.ring();
        const current = props.settle(props.value.*);
        const room = props.travel(current, thumb);
        access.range(&control.wd, .{
            .value = if (thumb == .start) current.start else current.end,
            .min = room.start,
            .max = room.end,
            .step = props.step,
            .editable = !props.disabled,
        });
    }
    if (props.disabled) _ = state.finish(props, true);

    const reading = props.read(state.gesture != null);
    paint(surface.wd.contentRectScale(), props, reading, rail, .{
        .ring = ring and !reading.active,
        .hot = surface.hovered and !ring and !reading.active,
    });
    return .{ .changed = !std.meta.eql(props.value.*, before), .commit = commit, .reading = reading };
}

fn handle(control: *controls.Control, props: Props, state: *State, thumb: Thumb) ?types.Commit(Interval) {
    var commit: ?types.Commit(Interval) = null;
    while (control.next()) |input| switch (input) {
        .key => |key| if (key.code == .escape) {
            if (state.gesture == null) continue;
            control.consume();
            _ = state.finish(props, true);
        } else {
            const current = props.settle(props.value.*);
            const room = props.travel(current, thumb);
            const move = keys.slide(key, keys.pageOf(room.start, room.end, props.step)) orelse continue;
            control.consume();
            if (state.is(.pointer)) continue;
            if (state.gesture == null) state.gesture = .{ .initial = current, .thumb = thumb, .source = .keyboard };
            const now = if (thumb == .start) current.start else current.end;
            props.change(thumb, switch (move) {
                .by => |count| now + count * props.step,
                .start => room.start,
                .end => room.end,
            });
        },
        .key_up => |key| if (state.is(.keyboard) and keys.slide(key, 1) != null) {
            commit = state.finish(props, false) orelse commit;
        },
        .blur => if (state.gesture) |gesture| if (gesture.thumb == thumb) {
            commit = state.finish(props, props.disabled) orelse commit;
        },
        .text => |string| {
            const typed = std.fmt.parseFloat(f64, string) catch continue;
            if (!std.math.isFinite(typed) or state.gesture != null) continue;
            state.gesture = .{ .initial = props.settle(props.value.*), .thumb = thumb, .source = .text };
            props.change(thumb, typed);
            commit = state.finish(props, false) orelse commit;
        },
        else => {},
    };
    return commit;
}

/// The brackets around the interval.
const Look = struct { top: i32 = 4, width: i32 = 5, stroke: i32 = 1, offset: i32 = 0 };

fn paint(rs: dvui.RectScale, props: Props, reading: Reading, rail: u31, state: struct { ring: bool, hot: bool }) void {
    const outer = theme.set(dim.tokens(reading.disabled));
    defer _ = theme.set(outer);
    const tokens = theme.current();
    const clip = dvui.clip(rs.r);
    defer dvui.clipSet(clip);
    var painter: Painter = .init(rs);
    // Runs before the clip is restored.
    defer painter.finish();

    if (state.hot) painter.rect(0, 0, rail, height, tokens.panel);
    if (state.ring) painter.border(0, 0, rail, height, 1, tokens.pink);
    const color = if (state.hot) tokens.paper else tokens.muted;
    painter.rect(0, 10, rail, 1, color);
    painter.rect(0, 8, 1, 5, color);
    painter.rect(rail - 1, 8, 1, 5, color);

    const start = props.pixel(reading.value.start, rail);
    const end = props.pixel(reading.value.end, rail);
    painter.rect(start, 10, end - start + 1, 1, if (reading.active) tokens.paper else tokens.blue);

    const look: Look = if (reading.active)
        .{ .top = 6, .width = 6, .stroke = 3, .offset = 1 }
    else if (state.hot) .{ .top = 3, .width = 7 } else .{};
    const bracket = if (reading.active or state.hot) tokens.paper else tokens.pink;
    const tall = height + 1 - 2 * look.top;
    const left = start - look.offset;
    const right = end + 1 + look.offset;
    for ([_]i32{ look.top, look.top + tall - 1 }) |y| {
        painter.rect(left, y, look.width, 1, bracket);
        painter.rect(right - look.width, y, look.width, 1, bracket);
    }
    painter.rect(left, look.top, look.stroke, tall, bracket);
    painter.rect(right - look.stroke, look.top, look.stroke, tall, bracket);
}

test "the ends keep their distance" {
    var interval: Interval = .{ .start = 12, .end = 36 };
    const props: Props = .{ .label = "LOOP", .value = &interval, .max = 60, .min_span = 2.5 };
    try std.testing.expectEqual(3, props.gap());
    props.change(.start, 50);
    try std.testing.expectEqual(Interval{ .start = 33, .end = 36 }, interval);
    props.change(.end, 0);
    try std.testing.expectEqual(Interval{ .start = 33, .end = 36 }, interval);
    try std.testing.expectEqual(Interval{ .start = 57, .end = 60 }, props.settle(.{ .start = 90, .end = 90 }));
}

test "endpoints read as signed durations" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings("00:36", try timestamp(arena.allocator(), 36));
    try std.testing.expectEqualStrings("-01:05", try timestamp(arena.allocator(), -65));
}

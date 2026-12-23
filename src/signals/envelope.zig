//! Attack, decay, sustain and release, drawn as the curve that they make.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../internal/control.zig");
const dim = @import("../internal/dim.zig");
const frames = @import("../internal/frame.zig");
const keys = @import("../internal/keys.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../internal/layout.zig");
const plot = @import("../internal/plot.zig");
const position = @import("../internal/position.zig");
const range = @import("../internal/range.zig");
const value = @import("../readouts/value.zig");
const Painter = @import("../internal/pixels.zig").Painter;

/// Attack, decay and release in seconds. Sustain is a level from 0 to 1.
pub const Shape = struct { attack: f64, decay: f64, sustain: f64, release: f64 };

pub const Reading = struct {
    value: Shape,
    span: f64,
    /// A drag is under way.
    active: bool,
    disabled: bool,
};

pub const Om = struct {
    /// Numbers for the four stages.
    values: bool = false,
    fill: bool = true,
};

pub const Props = struct {
    label: []const u8,
    /// The envelope writes here. Use `totemui.local` when nothing else owns the value.
    value: *Shape,
    /// The longest attack, decay or release, in seconds.
    span: f64 = 2,
    /// Plot size in whole pixels.
    width: f64 = 200,
    height: f64 = 72,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},

    fn read(props: Props, active: bool) Reading {
        return .{ .value = props.value.*, .span = props.span, .active = active, .disabled = props.disabled };
    }
};

pub const Result = types.Result(Reading, Shape);

const Stage = enum { attack, decay, sustain, release };

/// Handles stay whole inside the plot.
const edge = 5;

/// Where the curve bends, in pixels. Each stage has a quarter of the plot, and sustain holds the
/// third one.
const Curve = struct {
    span: f64,
    /// Travel of a stage, and of the level.
    quarter: i32,
    drop: i32,
    attack: position.Pixel,
    decay: position.Pixel,
    hold: position.Pixel,
    release: position.Pixel,

    fn of(shape: Shape, span: f64, width: i32, height: i32) Curve {
        const quarter = @divFloor(width - 2 * edge, 4);
        const drop = height - 2 * edge;
        const floor = edge + drop;
        const attack = edge + along(shape.attack, span, quarter);
        const decay = attack + along(shape.decay, span, quarter);
        const level = floor - whole(std.math.clamp(shape.sustain, 0, 1) * @as(f64, @floatFromInt(drop)));
        const hold = decay + (width - 2 * edge - 3 * quarter);
        return .{
            .span = span,
            .quarter = quarter,
            .drop = drop,
            .attack = .{ .x = attack, .y = edge },
            .decay = .{ .x = decay, .y = level },
            .hold = .{ .x = hold, .y = level },
            .release = .{ .x = hold + along(shape.release, span, quarter), .y = floor },
        };
    }

    fn along(seconds: f64, span: f64, quarter: i32) i32 {
        return whole(travel(seconds, span) * @as(f64, @floatFromInt(quarter)));
    }

    fn place(curve: Curve, stage: Stage) position.Pixel {
        return switch (stage) {
            .attack => curve.attack,
            .decay, .sustain => curve.decay,
            .release => curve.release,
        };
    }

    /// The handle nearest to the pointer. On a tie, such as a zero attack, the later one can still
    /// move away.
    fn nearest(curve: Curve, pointer: controls.Pointer) Stage {
        var best: Stage = .release;
        for ([_]Stage{ .decay, .attack }) |stage| {
            if (curve.distance(stage, pointer) < curve.distance(best, pointer)) best = stage;
        }
        return best;
    }

    fn distance(curve: Curve, stage: Stage, pointer: controls.Pointer) f64 {
        const at = curve.place(stage);
        return std.math.hypot(@as(f64, @floatFromInt(at.x)) - pointer.x, @as(f64, @floatFromInt(at.y)) - pointer.y);
    }
};

fn whole(number: f64) i32 {
    return @intFromFloat(range.round(number));
}

/// Squared travel, so the short times that matter most get the most room.
fn travel(seconds: f64, span: f64) f64 {
    return @sqrt(std.math.clamp(seconds / span, 0, 1));
}

fn timeAt(place: f64, span: f64) f64 {
    const inside = std.math.clamp(place, 0, 1);
    return range.round(inside * inside * span * 1000) / 1000;
}

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    contract.require("envelope", props.span > 0 and std.math.isFinite(props.span), "expected a positive span");
    const width = contract.check("envelope", range.pixels(props.width, 80));
    const height = contract.check("envelope", range.pixels(props.height, 32));
    var result: Result = .{ .reading = props.read(false) };
    var frame: frames.Frame(Reading) = .init(src, "Envelope", props.regions, result.reading, frames.outside(opts));
    defer frame.deinit();
    const named = frames.inside(opts, props.label);
    const stack = layout.column(@src(), .{ .gap = 4 }, .{ .role = .group, .label = named.label });
    defer stack.deinit();
    const outer = theme.set(dim.tokens(props.disabled));
    defer _ = theme.set(outer);

    result = drawControl(@src(), props, width, height, named);
    frame.reading = result.reading;
    if (props.om.values) drawValues(@src(), result.reading.value);
    return result;
}

fn drawValues(src: std.lang.SourceLocation, shape: Shape) void {
    const row = layout.row(src, .{ .gap = 6, .justify = .between }, .{ .expand = .horizontal });
    defer row.deinit();
    for (std.enums.values(Stage), 0..) |stage, i| {
        const pair = layout.row(@src(), .{ .gap = 4 }, .{ .id_extra = i });
        defer pair.deinit();
        const words = reads(shape, stage);
        const capitals = std.ascii.allocUpperString(dvui.currentWindow().arena(), words) catch words;
        const letter: []const u8 = switch (stage) {
            .attack => "A",
            .decay => "D",
            .sustain => "S",
            .release => "R",
        };
        label.draw(@src(), .{ .text = letter, .tone = .muted }, .{});
        value.draw(@src(), .{ .value = .{ .text = capitals }, .treatment = .plain }, .{});
    }
}

/// A stage in words: "500 ms", "1.2 s" or "60%".
fn reads(shape: Shape, stage: Stage) []const u8 {
    const arena = dvui.currentWindow().arena();
    const seconds = switch (stage) {
        .sustain => return arena.print("{d}%", .{range.round(shape.sustain * 100)}) catch "",
        .attack => shape.attack,
        .decay => shape.decay,
        .release => shape.release,
    };
    return (if (seconds < 1)
        arena.print("{d} ms", .{range.round(seconds * 1000)})
    else
        arena.print("{d} s", .{range.round(seconds * 100) / 100})) catch "";
}

/// A stage as percent of its travel, so that every key press moves its handle the same distance.
fn percent(shape: Shape, stage: Stage, span: f64) f64 {
    return range.round(100 * switch (stage) {
        .attack => travel(shape.attack, span),
        .decay => travel(shape.decay, span),
        .sustain => shape.sustain,
        .release => travel(shape.release, span),
    });
}

fn setPercent(shape: *Shape, stage: Stage, place: f64, span: f64) void {
    switch (stage) {
        .attack => shape.attack = timeAt(place / 100, span),
        .decay => shape.decay = timeAt(place / 100, span),
        .sustain => shape.sustain = place / 100,
        .release => shape.release = timeAt(place / 100, span),
    }
}

const Drag = struct {
    stage: Stage,
    initial: Shape,
    /// The last pointer, and the place it has led to.
    pointer: types.Point,
    at: types.Point,
};

const State = struct { drag: ?Drag = null };

fn drawControl(src: std.lang.SourceLocation, props: Props, width: u31, height: u31, opts: dvui.Options) Result {
    const size: dvui.Size = .{ .w = @floatFromInt(width), .h = @floatFromInt(height) };
    const canvas = layout.row(src, .{}, .{ .min_size_content = size });
    defer canvas.deinit();
    var surface: controls.Control = undefined;
    surface.init(@src(), .{ .size = size, .disabled = props.disabled }, plot.cover(size, opts));
    defer surface.deinit();
    const state = dvui.dataGetPtrDefault(null, surface.wd.id, "_envelope", State, .{});
    const before = props.value.*;
    var commit: ?types.Commit(Shape) = null;
    var target: Stage = .attack;

    while (surface.next()) |input| switch (input) {
        .press => |pointer| {
            const curve: Curve = .of(props.value.*, props.span, width, height);
            target = curve.nearest(pointer);
            state.drag = .{
                .stage = target,
                .initial = props.value.*,
                .pointer = .{ .x = pointer.x, .y = pointer.y },
                .at = .{ .x = switch (target) {
                    .attack => travel(props.value.attack, props.span),
                    .decay, .sustain => travel(props.value.decay, props.span),
                    .release => travel(props.value.release, props.span),
                }, .y = props.value.sustain },
            };
        },
        .drag => |pointer| if (state.drag) |*drag| {
            const curve: Curve = .of(props.value.*, props.span, width, height);
            const rate: f64 = if (pointer.fine) range.fine else 1;
            drag.at.x += (pointer.x - drag.pointer.x) / @as(f64, @floatFromInt(curve.quarter)) * rate;
            drag.at.y -= (pointer.y - drag.pointer.y) / @as(f64, @floatFromInt(curve.drop)) * rate;
            drag.pointer = .{ .x = pointer.x, .y = pointer.y };
            const seconds = timeAt(drag.at.x, props.span);
            switch (drag.stage) {
                .attack => props.value.attack = seconds,
                .decay, .sustain => {
                    props.value.decay = seconds;
                    props.value.sustain = range.round(std.math.clamp(drag.at.y, 0, 1) * 100) / 100;
                },
                .release => props.value.release = seconds,
            }
        },
        .release => if (state.drag) |drag| {
            state.drag = null;
            if (!std.meta.eql(props.value.*, drag.initial)) commit = .{ .value = props.value.*, .source = .pointer };
        },
        .cancel => cancel(state, props.value),
        else => {},
    };

    var held: ?Stage = null;
    var ring = false;
    for (std.enums.values(Stage)) |stage| {
        const at = Curve.of(props.value.*, props.span, width, height).place(stage);
        const word = dvui.currentWindow().arena().print("{s} {t}", .{ opts.label.?.text, stage }) catch @tagName(stage);
        var control: controls.Control = undefined;
        control.init(@src(), .{ .size = .all(11), .disabled = props.disabled, .keys = .{ .travel = true } }, .{
            .id_extra = @backingInt(stage),
            .role = .slider,
            .label = .{ .text = word },
            .tab_index = opts.tab_index,
            .rect = .{ .x = @floatFromInt(at.x - edge), .y = @floatFromInt(at.y - edge), .w = 11, .h = 11 },
        });
        defer control.deinit();
        if (stage == target) plot.handOver(&surface, &control);
        if (handle(&control, props, state, stage)) commit = .{ .value = props.value.*, .source = .keyboard };
        if (control.focused()) held = stage;
        ring = ring or control.ring();
        access.range(&control.wd, .{
            .value = percent(props.value.*, stage, props.span),
            .min = 0,
            .max = 100,
            .step = 1,
            .editable = !props.disabled,
        });
        access.valueText(&control.wd, reads(props.value.*, stage));
    }

    if (state.drag) |drag| held = drag.stage;
    paint(surface.wd.contentRectScale(), props, .of(props.value.*, props.span, width, height), .{
        .width = width,
        .height = height,
        .held = held,
        .hovered = surface.hovered and !props.disabled,
        .ring = ring,
    });
    return .{
        .changed = !std.meta.eql(props.value.*, before),
        .commit = commit,
        .reading = props.read(state.drag != null),
    };
}

/// Returns whether a key or assistive technology moved the stage.
fn handle(control: *controls.Control, props: Props, state: *State, stage: Stage) bool {
    var moved = false;
    while (control.next()) |input| {
        const current = percent(props.value.*, stage, props.span);
        const next = next: switch (input) {
            .key => |key| {
                if (key.code == .escape and state.drag != null) {
                    control.consume();
                    cancel(state, props.value);
                    continue;
                }
                const move = keys.slide(key, keys.pageOf(0, 100, 1)) orelse continue;
                control.consume();
                break :next contract.check("envelope", move.from(current, 0, 100, 1));
            },
            .text => |string| {
                const typed = std.fmt.parseFloat(f64, string) catch continue;
                break :next range.setting(typed, 0, 100, 1) catch continue;
            },
            else => continue,
        };
        if (next == current) continue;
        setPercent(props.value, stage, next, props.span);
        moved = true;
    }
    return moved;
}

fn cancel(state: *State, target: *Shape) void {
    const drag = state.drag orelse return;
    state.drag = null;
    target.* = drag.initial;
}

const Look = struct { width: i32, height: i32, held: ?Stage, hovered: bool, ring: bool };

fn paint(rs: dvui.RectScale, props: Props, curve: Curve, look: Look) void {
    const tokens = theme.current();
    const top = edge;
    const floor = edge + curve.drop;
    var painter: Painter = .init(rs);
    defer painter.finish();
    painter.rect(0, 0, look.width, look.height, tokens.ink);

    const points = [_]position.Pixel{ .{ .x = edge, .y = floor }, curve.attack, curve.decay, curve.hold, curve.release };
    if (props.om.fill) {
        const fill = tokens.ink.lerp(tokens.blue, 0.16);
        // The topmost pixel of the line in each column starts the fill.
        const tops = dvui.currentWindow().arena().alloc(i32, @intCast(look.width)) catch return;
        @memset(tops, floor);
        var path: position.PathIterator = .{ .points = &points };
        while (path.next()) |dot| {
            const place = &tops[@intCast(dot.x)];
            place.* = @min(place.*, dot.y);
        }
        for (tops, 0..) |y, x| painter.rect(x, y, 1, floor - y, fill);
    }
    for ([_]position.Pixel{ .{ .x = curve.attack.x, .y = top }, curve.decay, curve.hold }) |guide| {
        var y = guide.y;
        while (y < floor) : (y += 3) painter.rect(guide.x, y, 1, 1, tokens.line);
    }
    var path: position.PathIterator = .{ .points = &points };
    while (path.next()) |dot| painter.rect(dot.x, dot.y, 1, 1, tokens.blue);
    painter.border(0, 0, look.width, look.height, 1, if (look.ring) tokens.pink else tokens.line);

    for ([_]Stage{ .attack, .decay, .release }) |stage| {
        const at = curve.place(stage);
        const held = look.held == stage or (stage == .decay and look.held == .sustain);
        painter.rect(at.x - 3, at.y - 3, 7, 7, if (held) tokens.pink else tokens.ink);
        const border = if (look.hovered and !held) tokens.paper else tokens.pink;
        painter.border(at.x - 3, at.y - 3, 7, 7, 1, border);
    }
}

test "short times get the most room" {
    try std.testing.expectEqual(0.5, travel(0.5, 2));
    try std.testing.expectEqual(0.5, timeAt(0.5, 2));
    try std.testing.expectEqual(2, timeAt(7, 2));
    const curve: Curve = .of(.{ .attack = 0.5, .decay = 0.5, .sustain = 0.5, .release = 0.5 }, 2, 210, 90);
    try std.testing.expectEqual(position.Pixel{ .x = 30, .y = 5 }, curve.attack);
    try std.testing.expectEqual(position.Pixel{ .x = 55, .y = 45 }, curve.decay);
    try std.testing.expectEqual(position.Pixel{ .x = 105, .y = 45 }, curve.hold);
    try std.testing.expectEqual(position.Pixel{ .x = 130, .y = 85 }, curve.release);
}

test "a tie goes to the handle that can still move away" {
    const curve: Curve = .of(.{ .attack = 0, .decay = 0, .sustain = 1, .release = 0 }, 2, 200, 72);
    try std.testing.expectEqual(Stage.decay, curve.nearest(.{ .x = 5, .y = 5, .fine = false }));
}

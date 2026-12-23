//! A pad to strike and hold.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const access = @import("../internal/access.zig");
const art = @import("../internal/art.zig");
const binding = @import("../readouts/binding.zig");
const bindings = @import("../bindings.zig");
const controls = @import("../internal/control.zig");
const dim = @import("../internal/dim.zig");
const frames = @import("../internal/frame.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../internal/layout.zig");
const meter = @import("../readouts/meter.zig");
const part = @import("../internal/part.zig");
const range = @import("../internal/range.zig");
const text = @import("../internal/text.zig");
const value = @import("../readouts/value.zig");
const Painter = @import("../internal/pixels.zig").Painter;

pub const Reading = struct {
    action: []const u8,
    /// The pad is held down.
    active: bool,
    disabled: bool,
};

pub const Om = struct {
    binding: types.Part(Reading, binding.Props) = .off,
    /// Pressure of the last strike, from 0 to 1.
    pressure: types.Figure(Reading) = .off,
    /// Length of the last hold, in seconds.
    hold: types.Figure(Reading) = .off,
    /// The repeat rate in hertz.
    repeat: types.Figure(Reading) = .off,
};

pub const Props = struct {
    action: []const u8,
    /// A key that strikes the focused pad, next to Space and Enter.
    shortcut: ?[]const u8 = null,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Hit = struct {
    /// From 0 to 1. Always null for now: DVUI's pointer events carry no pressure.
    pressure: ?f64 = null,
    source: types.Source,
};

pub const Release = struct {
    /// Seconds since the hit.
    held: f64,
    /// The hold was cut short by a loss of focus, by another widget or by disabling the pad.
    cancelled: bool,
};

pub const Result = struct {
    hit: ?Hit = null,
    released: ?Release = null,
    reading: Reading,
};

/// What holds the pad down. Only the same pointer or key lets go of it.
const Strike = struct {
    owner: union(enum) { pointer, key: dvui.enums.Key },
    start: i128,
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    var result: Result = .{ .reading = .{ .action = props.action, .active = false, .disabled = props.disabled } };
    var frame: frames.Frame(Reading) = .init(src, "TriggerPad", props.regions, result.reading, frames.outside(opts));
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = 12 }, .{});
    defer stack.deinit();
    const om = props.om;
    {
        const row = layout.row(@src(), .{ .gap = 8, .cross = .center }, .{});
        defer row.deinit();
        result = drawPad(@src(), props, frames.inside(opts, props.action));
        frame.reading = result.reading;
        if (part.resolve(om.binding, result.reading)) |shown| binding.draw(@src(), shown, .{});
        if (om.hold != .off or om.repeat != .off) {
            const timing = layout.column(@src(), .{ .gap = 6 }, .{ .margin = .{ .x = 8 } });
            defer timing.deinit();
            switch (om.hold) {
                .off => {},
                .value => |seconds| value.draw(@src(), .{
                    .value = .{ .number = seconds },
                    .format = hundredths,
                    .treatment = .plain,
                    .om = .{ .prefix = .{ .text = "LAST HOLD" }, .unit = .{ .text = "s" } },
                }, .{}),
                .custom => |region| region.draw(result.reading),
            }
            switch (om.repeat) {
                .off => {},
                .value => |rate| value.draw(@src(), .{
                    .value = .{ .number = rate },
                    .treatment = .plain,
                    .om = .{ .prefix = .{ .text = "REPEAT" }, .unit = .{ .text = "Hz" } },
                }, .{}),
                .custom => |region| region.draw(result.reading),
            }
        }
    }
    switch (om.pressure) {
        .off => {},
        .value => |pressure| drawPressure(@src(), std.math.clamp(pressure, 0, 1)),
        .custom => |region| region.draw(result.reading),
    }
    return result;
}

fn hundredths(arena: std.mem.Allocator, seconds: f64) std.mem.Allocator.Error![]const u8 {
    return arena.print("{d:.2}", .{seconds});
}

fn drawPressure(src: std.lang.SourceLocation, level: f64) void {
    const stack = layout.column(src, .{ .gap = 4 }, .{});
    defer stack.deinit();
    label.draw(@src(), .{ .text = "LAST PRESSURE", .tone = .muted }, .{});
    const row = layout.row(@src(), .{ .gap = 4 }, .{});
    defer row.deinit();
    meter.draw(@src(), .{ .value = level, .max = 1, .fill = .segmented, .om = .{ .scale = .off } }, .{
        .margin = .{ .y = 2 },
        .label = .{ .text = "Last pressure" },
    });
    value.draw(@src(), .{
        .value = .{ .number = range.round(level * 100) },
        .treatment = .plain,
        .om = .{ .unit = .{ .text = "%" } },
    }, .{});
}

const side = 64;

fn drawPad(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    var control: controls.Control = undefined;
    control.init(src, .{ .size = .all(side), .disabled = props.disabled }, opts);
    defer control.deinit();
    if (props.shortcut) |shortcut| access.shortcut(&control.wd, shortcut);

    const strike = dvui.dataGetPtrDefault(null, control.wd.id, "_strike", ?Strike, null);
    var result: Result = .{ .reading = undefined };
    handle(&control, props, strike, &result);
    if (props.disabled) release(strike, &result, true);
    result.reading = .{ .action = props.action, .active = strike.* != null, .disabled = props.disabled };
    paint(&control, result.reading);
    return result;
}

fn handle(control: *controls.Control, props: Props, strike: *?Strike, result: *Result) void {
    while (control.next()) |input| switch (input) {
        .press => hit(strike, result, .{ .owner = .pointer, .start = dvui.frameTimeNS() }),
        .release => if (strike.*) |held| if (held.owner == .pointer) release(strike, result, false),
        .cancel => if (strike.*) |held| if (held.owner == .pointer) release(strike, result, true),
        .key => |key| if (strikes(props, key)) {
            control.consume();
            if (key.action == .down) hit(strike, result, .{ .owner = .{ .key = key.code }, .start = dvui.frameTimeNS() });
        },
        .key_up => |key| if (strike.*) |held| if (held.owner == .key and held.owner.key == key.code) {
            control.consume();
            release(strike, result, false);
        },
        .blur => release(strike, result, true),
        else => {},
    };
}

fn hit(strike: *?Strike, result: *Result, next: Strike) void {
    if (strike.* != null) return;
    strike.* = next;
    result.hit = .{ .source = if (next.owner == .pointer) .pointer else .keyboard };
}

fn release(strike: *?Strike, result: *Result, cancelled: bool) void {
    const held = strike.* orelse return;
    strike.* = null;
    const elapsed: f64 = @floatFromInt(dvui.frameTimeNS() - held.start);
    result.released = .{ .held = elapsed / std.time.ns_per_s, .cancelled = cancelled };
}

fn strikes(props: Props, key: dvui.Event.Key) bool {
    if (key.mod.control() or key.mod.command() or key.mod.alt()) return false;
    if (key.code == .space or key.code == .enter or key.code == .kp_enter) return true;
    const shortcut = props.shortcut orelse return false;
    const chord = bindings.Chord.parse(shortcut) catch return false;
    return chord.key == key.code;
}

// The face is 54px square. Its shadow, or its travel, takes the two pixels under it.
const face_x = 5;
const face_y = 4;
const face = 54;
const text_width = face - 2 * 3;

fn paint(control: *const controls.Control, reading: Reading) void {
    const tokens = dim.tokens(reading.disabled);
    const active = reading.active;
    const hot = control.hot() and !active;
    const y: i32 = if (active) face_y + 2 else face_y;
    const rs = control.wd.contentRectScale();
    var painter: Painter = .init(rs);
    if (hot) painter.rect(0, 0, side, side, tokens.panel);
    if (active) {
        painter.rect(face_x, y, face, face, tokens.pink);
    } else {
        painter.rect(face_x, y + 2, face, face, tokens.line);
        painter.rect(face_x + 1, y + 1, face - 2, face - 2, tokens.panel);
        painter.border(face_x, y, face, face, 1, tokens.line);
        if (hot) {
            painter.art(art.corners_wide, face_x, y, tokens.paper);
        } else {
            painter.art(art.corners, face_x, y, tokens.pink);
        }
        control.drawRing(&painter, .pink);
    }
    painter.finish();

    const shown = fitted(reading.action);
    const x = face_x + 3 + range.round((text_width - text.body.width(shown)) / 2);
    text.paint(rs, shown, @floatCast(x), @floatFromInt(y + 21), .{
        .color = if (active) tokens.ink else if (hot) tokens.pink else tokens.paper,
    });
}

/// As much of the action as the face has room for.
fn fitted(action: []const u8) []const u8 {
    if (text.body.width(action) <= text_width) return action;
    const ellipsis = "…";
    const room = text_width - text.body.width(ellipsis);
    var end: usize = 0;
    var codepoints = (std.unicode.Utf8View.init(action) catch return action).iterator();
    while (codepoints.nextCodepointSlice()) |codepoint| {
        if (text.body.width(action[0 .. end + codepoint.len]) > room) break;
        end += codepoint.len;
    }
    return dvui.currentWindow().arena().print("{s}{s}", .{ action[0..end], ellipsis }) catch action;
}

test "Space, Enter and the shortcut strike, without modifiers" {
    const props: Props = .{ .action = "HIT", .shortcut = "K" };
    const key = struct {
        fn press(code: dvui.enums.Key, mod: dvui.enums.Mod) dvui.Event.Key {
            return .{ .code = code, .action = .down, .mod = mod };
        }
    };
    try std.testing.expect(strikes(props, key.press(.space, .none)));
    try std.testing.expect(strikes(props, key.press(.enter, .none)));
    try std.testing.expect(strikes(props, key.press(.k, .none)));
    try std.testing.expect(strikes(props, key.press(.k, .lshift)));
    try std.testing.expect(!strikes(props, key.press(.k, .lcontrol)));
    try std.testing.expect(!strikes(props, key.press(.j, .none)));
}

test "a strike holds until it is released once" {
    var strike: ?Strike = null;
    var result: Result = .{ .reading = undefined };
    hit(&strike, &result, .{ .owner = .pointer, .start = 0 });
    hit(&strike, &result, .{ .owner = .{ .key = .k }, .start = 0 });
    try std.testing.expectEqual(.pointer, result.hit.?.source);
    try std.testing.expect(strike.?.owner == .pointer);
}

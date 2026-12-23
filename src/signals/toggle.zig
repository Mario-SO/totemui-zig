//! A two-position switch, drawn as the contact it closes.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const art = @import("../internal/art.zig");
const binding = @import("../readouts/binding.zig");
const frames = @import("../internal/frame.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../internal/layout.zig");
const live = @import("../readouts/live.zig");
const part = @import("../internal/part.zig");
const state_lamp = @import("../readouts/state_lamp.zig");
const time = @import("../readouts/time.zig");
const controls = @import("../internal/control.zig");
const Painter = @import("../internal/pixels.zig").Painter;

pub const Reading = struct { label: []const u8, checked: bool, disabled: bool };

pub const LabelProps = types.Owned(label.Props, &.{"text"});
pub const StateLampProps = types.Owned(state_lamp.Props, &.{"state"});

pub const Om = struct {
    label: types.Part(Reading, LabelProps) = .off,
    binding: types.Part(Reading, binding.Props) = .off,
    /// A lamp that says ON or OFF.
    state: types.Part(Reading, StateLampProps) = .off,
    activity: types.Part(Reading, live.Props) = .off,
    /// What the switch acts on.
    effect: types.Caption(Reading, label.Props) = .off,
    last_change: types.Part(Reading, time.Props) = .off,
};

pub const Props = struct {
    label: []const u8,
    /// The switch writes here. Use `totemui.local` when nothing else owns the value.
    checked: *bool,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Result = types.Result(Reading, bool);

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    var reading: Reading = .{ .label = props.label, .checked = props.checked.*, .disabled = props.disabled };
    var frame: frames.Frame(Reading) = .init(src, "Switch", props.regions, reading, frames.outside(opts));
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = 6 }, .{});
    defer stack.deinit();

    if (part.resolve(props.om.label, reading)) |shown| {
        label.draw(@src(), types.complete(label.Props, shown, .{ .text = props.label }), .{});
    }
    var source: ?types.Source = null;
    {
        const row = layout.row(@src(), .{ .gap = 8, .cross = .center }, .{});
        defer row.deinit();
        source = drawContact(@src(), props, frames.inside(opts, props.label));
        reading.checked = props.checked.*;
        frame.reading = reading;
        if (part.resolve(props.om.binding, reading)) |shown| binding.draw(@src(), shown, .{});
        if (props.om.state != .off) {
            const lifted = layout.row(@src(), .{}, .{ .padding = .{ .h = 1 } });
            defer lifted.deinit();
            if (part.resolve(props.om.state, reading)) |shown| {
                const state: state_lamp.State = if (reading.checked) .on else .off;
                state_lamp.draw(@src(), types.complete(state_lamp.Props, shown, .{ .state = state }), .{});
            }
        }
    }
    if (part.resolve(props.om.activity, reading)) |shown| live.draw(@src(), shown, .{});
    part.caption(@src(), props.om.effect, reading, .muted, .{});
    if (part.resolve(props.om.last_change, reading)) |shown| {
        const row = layout.row(@src(), .{ .gap = 6, .cross = .center }, .{});
        defer row.deinit();
        label.draw(@src(), .{ .text = "CHANGED", .tone = .muted }, .{});
        time.draw(@src(), shown, .{});
    }
    return .{
        .changed = source != null,
        .commit = if (source) |by| .{ .value = reading.checked, .source = by } else null,
        .reading = reading,
    };
}

const width = 52;
const height = 28;

fn drawContact(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) ?types.Source {
    var control: controls.Control = undefined;
    const defaults: dvui.Options = .{ .role = .ak_switch };
    control.init(src, .{ .size = .{ .w = width, .h = height }, .disabled = props.disabled }, defaults.override(opts));
    defer control.deinit();
    const clicked = control.click();
    if (clicked != null) props.checked.* = !props.checked.*;
    access.toggled(&control.wd, props.checked.*);

    const on = props.checked.*;
    const tokens = theme.current();
    const color, const arm, const hint = if (control.pressed())
        .{ if (on) tokens.paper else tokens.red, tokens.red, tokens.green }
    else if (control.hot())
        .{ if (on) tokens.green else tokens.paper, tokens.paper, tokens.green }
    else
        .{ if (on) tokens.green else tokens.muted, tokens.muted, null };

    const alpha = dvui.alpha(if (props.disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);
    var painter: Painter = .init(control.wd.contentRectScale());
    if (control.hot()) painter.rect(0, 0, width, height, tokens.panel);
    // The wires at both sides.
    painter.rect(3, 15, 7, 2, tokens.muted);
    painter.rect(width - 10, 15, 7, 2, tokens.muted);
    if (on) painter.rect(13, 15, 26, 2, color) else painter.art(art.contact, 14, 6, arm);
    const hint_y: i32 = if (on) 9 else 5;
    if (hint) |green| painter.rect(24, hint_y, 5, 2, green);
    terminal(&painter, 9, color, true);
    terminal(&painter, 35, color, on);
    control.drawRing(&painter, .green);
    painter.finish();
    return clicked;
}

fn terminal(painter: *Painter, x: i32, color: dvui.Color, filled: bool) void {
    painter.rect(x, 12, 8, 8, theme.current().ink);
    painter.border(x, 12, 8, 8, 2, color);
    if (filled) painter.rect(x + 3, 15, 2, 2, color);
}

//! Commands for playback, and where it is.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const art = @import("../internal/art.zig");
const binding = @import("../readouts/binding.zig");
const button = @import("button.zig");
const controls = @import("../internal/control.zig");
const frames = @import("../internal/frame.zig");
const glyph = @import("../internal/glyph.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../internal/layout.zig");
const part = @import("../internal/part.zig");
const pixels = @import("../internal/pixels.zig");
const range = @import("../internal/range.zig");
const text = @import("../internal/text.zig");
const time = @import("../readouts/time.zig");
const value = @import("../readouts/value.zig");
const Painter = pixels.Painter;

pub const Command = enum { back, play, pause, stop, forward };
pub const Playback = enum { paused, playing, stopped };

pub const Reading = struct {
    label: []const u8,
    playback: Playback,
    /// Seconds.
    position: f64,
    duration: f64,
    /// How much has played, from 0 to 1.
    fraction: f64,
    disabled: bool,
};

pub const LabelProps = types.Owned(label.Props, &.{"text"});
/// Both times are elapsed time, and only the position has an arrow.
pub const ClockProps = types.Owned(time.Props, &.{ "value", "arrow" });
pub const ProgressProps = types.Owned(value.Props, &.{"value"});

pub const Om = struct {
    status: types.Part(Reading, LabelProps) = .off,
    clock: types.Part(Reading, struct { position: ClockProps = .{}, duration: ClockProps = .{} }) = .off,
    speed: union(enum) { off, rate: f64, with: value.Props, custom: types.Region(Reading) } = .off,
    /// A bar, and the percentage.
    progress: types.Part(Reading, ProgressProps) = .off,
    binding: types.Part(Reading, binding.Props) = .off,
};

pub const Props = struct {
    label: []const u8,
    playback: Playback,
    position: f64,
    duration: f64,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Result = struct {
    /// What a button asked for this frame. The playback is yours to change.
    command: ?Command,
    reading: Reading,
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    const reading: Reading = .{
        .label = props.label,
        .playback = props.playback,
        .position = props.position,
        .duration = props.duration,
        .fraction = played(props.position, props.duration),
        .disabled = props.disabled,
    };
    var frame: frames.Frame(Reading) = .init(src, "Transport", props.regions, reading, frames.outside(opts));
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = 6 }, .{});
    defer stack.deinit();

    const om = props.om;
    if (part.resolve(om.status, reading)) |shown| drawStatus(@src(), props.playback, shown);
    const command = drawControl(@src(), props, frames.inside(opts, props.label));
    if (part.resolve(om.clock, reading)) |shown| {
        const row = layout.row(@src(), .{ .gap = 6, .cross = .center }, .{});
        defer row.deinit();
        time.draw(@src(), types.complete(time.Props, shown.position, .{
            .value = time.Input{ .elapsed = props.position },
            .arrow = true,
        }), .{});
        text.draw(@src(), "/", .{ .color = theme.current().line, .dy = 1 }, .{});
        time.draw(@src(), types.complete(time.Props, shown.duration, .{
            .value = time.Input{ .elapsed = props.duration },
            .arrow = false,
        }), .{});
    }
    switch (om.speed) {
        .off => {},
        .rate => |rate| drawSpeed(@src(), .{ .value = .{
            .text = dvui.currentWindow().arena().print("{d:.2}", .{rate}) catch "-",
        } }),
        .with => |shown| drawSpeed(@src(), shown),
        .custom => |region| region.draw(reading),
    }
    if (part.resolve(om.progress, reading)) |shown| {
        const row = layout.row(@src(), .{ .gap = 8, .cross = .center }, .{});
        defer row.deinit();
        drawSegments(@src(), reading.fraction);
        var percentage = types.complete(value.Props, shown, .{
            .value = value.Content{ .number = range.round(reading.fraction * 100) },
        });
        percentage.treatment = shown.treatment orelse .plain;
        if (percentage.om.unit == .off) percentage.om.unit = .{ .text = "%" };
        value.draw(@src(), percentage, .{});
    }
    if (part.resolve(om.binding, reading)) |shown| binding.draw(@src(), shown, .{});
    return .{ .command = command, .reading = reading };
}

fn played(position: f64, duration: f64) f64 {
    return if (duration > 0) std.math.clamp(position / duration, 0, 1) else 0;
}

fn drawStatus(src: std.lang.SourceLocation, playback: Playback, shown: LabelProps) void {
    const row = layout.row(src, .{ .gap = 6, .cross = .center }, .{});
    defer row.deinit();
    const word, const tone: types.Tone, const picture = switch (playback) {
        .playing => .{ "PLAYING", .green, art.status_playing },
        .paused => .{ "PAUSED", .pink, art.status_paused },
        .stopped => .{ "STOPPED", .red, art.status_stopped },
    };
    glyph.draw(@src(), picture, theme.tone(tone), .{});
    var titled = types.complete(label.Props, shown, .{ .text = word });
    titled.tone = shown.tone orelse tone;
    label.draw(@src(), titled, .{});
}

fn drawSpeed(src: std.lang.SourceLocation, shown: value.Props) void {
    var speed = shown;
    speed.treatment = shown.treatment orelse .plain;
    if (speed.om.prefix == .off) speed.om.prefix = .{ .text = "RATE" };
    if (speed.om.unit == .off) speed.om.unit = .{ .text = "X" };
    value.draw(src, speed, .{});
}

const segments = 10;
/// A segment and the space after it.
const pitch = 10;
const segment_width = 8;
const bar_width = segments * pitch - (pitch - segment_width);
const bar_height = 5;

fn drawSegments(src: std.lang.SourceLocation, fraction: f64) void {
    var wd = glyph.place(src, .{ .w = bar_width, .h = bar_height }, .{});
    const tokens = theme.current();
    const fill: f32 = @floatCast(range.round(fraction * bar_width));
    var painter: Painter = .init(wd.contentRectScale());
    for (0..segments) |i| {
        const x = pixels.number(i * pitch);
        const filled = std.math.clamp(fill - x, 0, segment_width);
        painter.rect(x, 0, filled, bar_height, tokens.blue);
        painter.rect(x + filled, 0, segment_width - filled, bar_height, tokens.line);
    }
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

fn drawControl(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) ?Command {
    const defaults: dvui.Options = .{ .role = .group };
    var group = defaults.override(opts);
    group.tab_index = null;
    const row = layout.row(src, .{ .gap = 4, .cross = .center }, group);
    defer row.deinit();

    const running = props.playback == .playing;
    const back = button.draw(@src(), .{ .action = "<", .disabled = props.disabled }, .{
        .label = .{ .text = "Back" },
        .tab_index = opts.tab_index,
    });
    const toggled = drawPlay(@src(), running, props.disabled, opts.tab_index);
    const stopped = drawStop(@src(), props.playback == .stopped, props.disabled, opts.tab_index);
    const forward = button.draw(@src(), .{ .action = ">", .disabled = props.disabled }, .{
        .label = .{ .text = "Forward" },
        .tab_index = opts.tab_index,
    });
    if (back.clicked != null) return .back;
    if (toggled) return if (running) .pause else .play;
    if (stopped) return .stop;
    if (forward.clicked != null) return .forward;
    return null;
}

const button_size = 27;

fn drawPlay(src: std.lang.SourceLocation, running: bool, disabled: bool, tab_index: ?u16) bool {
    var control: controls.Control = undefined;
    control.init(src, .{ .size = .all(button_size), .disabled = disabled }, .{
        .label = .{ .text = if (running) "Pause" else "Play" },
        .tab_index = tab_index,
    });
    defer control.deinit();
    const clicked = control.click() != null;

    const alpha = dvui.alpha(if (disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);
    const tokens = theme.current();
    const active = control.pressed();
    const back, const color = if (active)
        .{ tokens.paper, tokens.ink }
    else if (control.hot())
        .{ tokens.blue, tokens.ink }
    else
        .{ null, if (running) tokens.green else tokens.blue };
    const inset = (button_size - 21) / 2;
    var painter: Painter = .init(control.wd.contentRectScale());
    if (back) |fill| painter.rect(inset, inset, 21, 21, fill);
    const y: f32 = if (active) inset + 1 else inset;
    painter.art(if (running) art.pause else art.play, inset, y, color);
    control.drawRing(&painter, .blue);
    painter.finish();
    return clicked;
}

fn drawStop(src: std.lang.SourceLocation, filled: bool, disabled: bool, tab_index: ?u16) bool {
    var control: controls.Control = undefined;
    control.init(src, .{ .size = .all(button_size), .disabled = disabled }, .{
        .label = .{ .text = "Stop" },
        .tab_index = tab_index,
    });
    defer control.deinit();
    const clicked = control.click() != null;

    const alpha = dvui.alpha(if (disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);
    const tokens = theme.current();
    const side = 9;
    const inset = (button_size - side) / 2;
    var painter: Painter = .init(control.wd.contentRectScale());
    if (control.pressed()) {
        painter.rect(inset, inset + 1, side, side, tokens.paper);
    } else {
        // Under the pointer the outline is three pixels thick.
        const grow: f32 = if (control.hot()) 2 else 0;
        painter.border(inset - grow, inset - grow, side + 2 * grow, side + 2 * grow, 1 + grow, tokens.red);
        if (filled) painter.rect(inset, inset, side, side, tokens.red);
    }
    control.drawRing(&painter, .red);
    painter.finish();
    return clicked;
}

test "the fraction stays inside its range" {
    try std.testing.expectEqual(0.4, played(24, 60));
    try std.testing.expectEqual(1, played(90, 60));
    try std.testing.expectEqual(0, played(-3, 60));
    try std.testing.expectEqual(0, played(3, 0));
}

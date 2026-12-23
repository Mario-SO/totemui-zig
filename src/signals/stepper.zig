//! A number that moves one step at a time.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const art = @import("../internal/art.zig");
const binding = @import("../readouts/binding.zig");
const button = @import("button.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../internal/control.zig");
const delta = @import("../readouts/delta.zig");
const frames = @import("../internal/frame.zig");
const glyph = @import("../internal/glyph.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../internal/layout.zig");
const number = @import("../internal/number.zig");
const part = @import("../internal/part.zig");
const range = @import("../internal/range.zig");
const value = @import("../readouts/value.zig");

pub const Reading = struct {
    label: []const u8,
    value: f64,
    min: f64,
    max: f64,
    step: f64,
    default_value: ?f64,
    disabled: bool,
};

pub const LabelProps = types.Owned(label.Props, &.{"text"});
pub const CaptionProps = types.Owned(value.Props, &.{"value"});
pub const DeltaProps = types.Owned(delta.Props, &.{"current"});

pub const Om = struct {
    label: types.Part(Reading, LabelProps) = .off,
    /// Both ends of the range.
    limits: types.Part(Reading, struct { min: CaptionProps = .{}, max: CaptionProps = .{} }) = .off,
    /// Shows `default_value`, if there is one.
    default: types.Part(Reading, CaptionProps) = .off,
    delta: types.Part(Reading, DeltaProps) = .off,
    binding: types.Part(Reading, binding.Props) = .off,
};

pub const Props = struct {
    label: []const u8,
    value: *f64,
    min: f64 = 0,
    max: f64 = 100,
    step: f64 = 1,
    default_value: ?f64 = null,
    /// How the value, its limits and its default read.
    format: ?number.Format = null,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},

    fn settle(props: Props, wanted: f64) f64 {
        return contract.check("stepper", range.setting(wanted, props.min, props.max, props.step));
    }

    fn read(props: Props) Reading {
        return .{
            .label = props.label,
            .value = props.settle(props.value.*),
            .min = props.min,
            .max = props.max,
            .step = props.step,
            .default_value = props.default_value,
            .disabled = props.disabled,
        };
    }
};

pub const Result = types.Result(Reading, f64);

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    var reading = props.read();
    var frame: frames.Frame(Reading) = .init(src, "Stepper", props.regions, reading, frames.outside(opts));
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = 6 }, .{});
    defer stack.deinit();

    const om = props.om;
    if (part.resolve(om.label, reading)) |shown| {
        label.draw(@src(), types.complete(label.Props, shown, .{ .text = props.label }), .{});
    }
    const commit = drawControl(@src(), props, reading.value, frames.inside(opts, props.label));
    reading = props.read();
    frame.reading = reading;

    if (part.resolve(om.limits, reading)) |shown| {
        const row = layout.row(@src(), .{ .gap = 12, .cross = .center }, .{});
        defer row.deinit();
        caption(@src(), "MIN", props.min, shown.min, props.format);
        caption(@src(), "MAX", props.max, shown.max, props.format);
    }
    if (om.default == .custom) om.default.custom.draw(reading) else if (props.default_value) |default| {
        if (part.resolve(om.default, reading)) |shown| {
            const row = layout.row(@src(), .{ .gap = 6, .cross = .center }, .{});
            defer row.deinit();
            glyph.draw(@src(), art.home, theme.tone(.pink), .{});
            caption(@src(), "DEFAULT", default, shown, props.format);
        }
    }
    if (part.resolve(om.delta, reading)) |shown| {
        delta.draw(@src(), types.complete(delta.Props, shown, .{ .current = reading.value }), .{});
    }
    if (part.resolve(om.binding, reading)) |shown| binding.draw(@src(), shown, .{});
    return .{ .changed = commit != null, .commit = commit, .reading = reading };
}

fn drawControl(src: std.lang.SourceLocation, props: Props, current: f64, opts: dvui.Options) ?types.Commit(f64) {
    const arena = dvui.currentWindow().arena();
    const defaults: dvui.Options = .{ .role = .group };
    var group = defaults.override(opts);
    group.tab_index = null;
    const row = layout.row(src, .{ .gap = 6, .cross = .center }, group);
    defer row.deinit();

    const down = button.draw(@src(), .{ .action = "-", .disabled = props.disabled or current <= props.min }, .{
        .label = .{ .text = arena.print("Decrease {s}", .{props.label}) catch props.label },
        .tab_index = opts.tab_index,
    });
    {
        const alpha = dvui.alpha(if (props.disabled) controls.disabled_alpha else 1);
        defer dvui.alphaSet(alpha);
        const text = number.text(props.format, current);
        // Assistive technology announces a status when it changes.
        const status = layout.row(@src(), .{}, .{ .role = .status, .label = .{ .text = text } });
        defer status.deinit();
        value.draw(@src(), .{ .value = .{ .text = text } }, .{});
    }
    const up = button.draw(@src(), .{ .action = "+", .disabled = props.disabled or current >= props.max }, .{
        .label = .{ .text = arena.print("Increase {s}", .{props.label}) catch props.label },
        .tab_index = opts.tab_index,
    });

    const source = down.clicked orelse up.clicked orelse return null;
    const direction: f64 = if (down.clicked != null) -1 else 1;
    const next = props.settle(current + direction * props.step);
    if (next == current) return null;
    props.value.* = next;
    dvui.refresh(null, @src(), row.wd.id);
    return .{ .value = next, .source = source };
}

fn caption(src: std.lang.SourceLocation, title: []const u8, amount: f64, shown: CaptionProps, format: ?number.Format) void {
    var props = types.complete(value.Props, shown, .{ .value = value.Content{ .number = amount } });
    props.treatment = shown.treatment orelse .plain;
    props.format = shown.format orelse format;
    if (props.om.prefix == .off) props.om.prefix = .{ .text = title };
    value.draw(src, props, .{});
}

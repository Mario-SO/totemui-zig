//! One line of a list that can be selected on its own.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const art = @import("../internal/art.zig");
const binding = @import("../readouts/binding.zig");
const controls = @import("../internal/control.zig");
const frames = @import("../internal/frame.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../internal/layout.zig");
const part = @import("../internal/part.zig");
const sparkline = @import("../readouts/sparkline.zig");
const text = @import("../internal/text.zig");
const value = @import("../readouts/value.zig");
const Painter = @import("../internal/pixels.zig").Painter;

pub const Reading = struct { name: []const u8, selected: bool, disabled: bool };

pub const Om = struct {
    binding: types.Part(Reading, binding.Props) = .off,
    metadata: types.Part(Reading, struct { label: []const u8, value: []const u8 }) = .off,
    /// Percentage points, including zero.
    confidence: types.Figure(Reading) = .off,
    preview: types.Part(Reading, sparkline.Props) = .off,
};

pub const Props = struct {
    name: []const u8,
    /// The row writes here. Use `totemui.local` when nothing else owns the value.
    selected: *bool,
    disabled: bool = false,
    /// Width of the row itself. Null fills the width that the parent gives.
    width: ?f32 = 165,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Result = types.Result(Reading, bool);

const height = 30;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    var reading: Reading = .{ .name = props.name, .selected = props.selected.*, .disabled = props.disabled };
    const fills = props.width == null;
    var outside = frames.outside(opts);
    if (fills and outside.expand == null) outside.expand = .horizontal;
    const across: dvui.Options = .{ .expand = outside.expand };
    var frame: frames.Frame(Reading) = .init(src, "OptionRow", props.regions, reading, outside);
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = 6 }, across);
    defer stack.deinit();

    var source: ?types.Source = null;
    {
        const row = layout.row(@src(), .{ .justify = .end }, .{
            .min_size_content = .{ .w = props.width orelse 0, .h = height },
            .expand = if (fills) .horizontal else null,
        });
        defer row.deinit();
        // The button covers the row, and the binding sits on top of it.
        var button = frames.inside(opts, props.name);
        button.rect = row.wd.contentRect().justSize();
        source = drawButton(@src(), props, button);
        reading.selected = props.selected.*;
        frame.reading = reading;
        if (props.om.binding != .off) {
            const block = layout.row(@src(), .{}, .{ .padding = .{ .y = 4, .w = 8 } });
            defer block.deinit();
            if (part.resolve(props.om.binding, reading)) |shown| binding.draw(@src(), shown, .{});
        }
    }
    if (part.resolve(props.om.metadata, reading)) |shown| {
        const row = layout.row(@src(), .{ .gap = 6 }, .{});
        defer row.deinit();
        label.draw(@src(), .{ .text = shown.label, .tone = .muted }, .{});
        label.draw(@src(), .{ .text = shown.value, .tone = .green }, .{});
    }
    switch (props.om.confidence) {
        .off => {},
        .value => |points| value.draw(@src(), .{
            .value = .{ .number = points },
            .treatment = .plain,
            .om = .{ .prefix = .{ .text = "CONFIDENCE" }, .unit = .{ .text = "%" } },
        }, .{}),
        .custom => |region| region.draw(reading),
    }
    if (part.resolve(props.om.preview, reading)) |shown| {
        var preview = shown;
        preview.plot = preview.plot orelse .stepped;
        preview.om.latest = preview.om.latest orelse .off;
        sparkline.draw(@src(), preview, .{});
    }
    return .{
        .changed = source != null,
        .commit = if (source) |by| .{ .value = reading.selected, .source = by } else null,
        .reading = reading,
    };
}

fn drawButton(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) ?types.Source {
    var control: controls.Control = undefined;
    control.init(src, .{ .size = .{ .w = props.width orelse 0, .h = height }, .disabled = props.disabled }, opts);
    defer control.deinit();
    const clicked = control.click();
    if (clicked != null) props.selected.* = !props.selected.*;
    access.toggled(&control.wd, props.selected.*);

    const selected = props.selected.*;
    const active = control.pressed();
    const hot = control.hot();
    const color = theme.tone(if (active) .blue else if (selected or hot) .paper else .muted);
    // Focus and a press nudge the content.
    const dx: f32 = if (active) 2 else if (control.ring()) 1 else 0;
    const dy: f32 = if (active or control.ring()) 1 else 0;

    const alpha = dvui.alpha(if (props.disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);
    const rs = control.wd.contentRectScale();
    const size = control.wd.contentRect().size();
    var painter: Painter = .init(rs);
    if (active or hot) painter.rect(0, 0, size.w, size.h, theme.current().panel);
    if (active) painter.rect(0, 0, 2, size.h, theme.tone(.blue));
    const lamp = if (selected) art.lamp_selected else art.lamp_off;
    painter.art(lamp, 8 + dx, 8 + dy, theme.tone(if (selected) .blue else .muted));
    control.drawRing(&painter, .blue);
    painter.finish();

    const clip = dvui.clip(painter.physical(0, 0, size.w - 8, size.h));
    defer dvui.clipSet(clip);
    text.paint(rs, props.name, 27 + dx, 8 + dy, .{ .color = color, .dy = 1 });
    return clicked;
}

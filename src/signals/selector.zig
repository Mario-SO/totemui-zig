//! One choice from a few, all of them visible.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const binding = @import("../readouts/binding.zig");
const access = @import("../internal/access.zig");
const controls = @import("../internal/control.zig");
const frames = @import("../internal/frame.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../internal/layout.zig");
const part = @import("../internal/part.zig");
const sparkline = @import("../readouts/sparkline.zig");
const text = @import("../internal/text.zig");
const value = @import("../readouts/value.zig");
const Painter = @import("../internal/pixels.zig").Painter;

pub const Option = struct {
    id: []const u8,
    label: []const u8,
    code: ?[]const u8 = null,
    description: ?[]const u8 = null,
    disabled: bool = false,
};

pub const Reading = struct {
    label: []const u8,
    value: []const u8,
    selected: ?Option,
    options: []const Option,
    disabled: bool,
};

/// What a custom face receives.
pub const Face = struct { option: Option, checked: bool };

pub const LabelProps = types.Owned(label.Props, &.{"text"});

pub const Om = struct {
    label: types.Part(Reading, LabelProps) = .off,
    bindings: []const binding.Props = &.{},
    /// `.on` prints the description of the selected option.
    description: union(enum) { off, on, text: []const u8, with: label.Props, custom: types.Region(Reading) } = .off,
    mode: types.Caption(Reading, label.Props) = .off,
    preview: types.Part(Reading, value.Props) = .off,
    trend: types.Part(Reading, sparkline.Props) = .off,
    previous: types.Caption(Reading, label.Props) = .off,
};

pub const Arrangement = union(enum) {
    /// Options in one row.
    row,
    /// A grid with this many columns, each as wide as its widest option.
    columns: usize,
    /// As many options per line as fit in the width of the parent.
    wrap,
};

pub const Props = struct {
    label: []const u8,
    /// The id of the selected option. The selector writes ids from `options` here.
    value: *[]const u8,
    options: []const Option,
    arrangement: Arrangement = .row,
    /// Draw the inside of each option yourself. It sits in the middle of the option's face.
    face: ?types.Region(Face) = null,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Result = types.Result(Reading, []const u8);

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    const before = props.value.*;
    var reading = read(props);
    var outside = frames.outside(opts);
    if (props.arrangement == .wrap and outside.expand == null) outside.expand = .horizontal;
    const across: dvui.Options = .{ .expand = outside.expand };
    var frame: frames.Frame(Reading) = .init(src, "Selector", props.regions, reading, outside);
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = theme.current().gap }, across);
    defer stack.deinit();

    const om = props.om;
    if (part.resolve(om.label, reading)) |shown| {
        var titled = types.complete(label.Props, shown, .{ .text = props.label });
        titled.tone = shown.tone orelse .muted;
        label.draw(@src(), titled, .{});
    }
    const source = drawOptions(@src(), props, frames.inside(opts, props.label));
    reading = read(props);
    frame.reading = reading;

    if (om.bindings.len > 0) {
        const row = layout.row(@src(), .{ .gap = 6 }, .{});
        defer row.deinit();
        for (om.bindings, 0..) |shown, i| binding.draw(@src(), shown, .{ .id_extra = i });
    }
    const Caption = types.Caption(Reading, label.Props);
    part.caption(@src(), @as(Caption, switch (om.description) {
        .off => .off,
        .on => if (reading.selected) |option|
            if (option.description) |string| .{ .text = string } else .off
        else
            .off,
        .text => |string| .{ .text = string },
        .with => |with| .{ .with = with },
        .custom => |region| .{ .custom = region },
    }), reading, .muted, .{});
    titledCaption(@src(), "MODE", om.mode, reading, .green);
    if (part.resolve(om.preview, reading)) |shown| {
        var preview = shown;
        preview.treatment = preview.treatment orelse .plain;
        value.draw(@src(), preview, .{});
    }
    if (part.resolve(om.trend, reading)) |shown| {
        var trend = shown;
        if (trend.om.latest == null) trend.om.latest = .off;
        sparkline.draw(@src(), trend, .{});
    }
    titledCaption(@src(), "PREV", om.previous, reading, .pink);
    return .{
        .changed = !std.mem.eql(u8, before, props.value.*),
        .commit = if (source) |by| .{ .value = props.value.*, .source = by } else null,
        .reading = reading,
    };
}

fn read(props: Props) Reading {
    return .{
        .label = props.label,
        .value = props.value.*,
        .selected = if (find(props.options, props.value.*)) |i| props.options[i] else null,
        .options = props.options,
        .disabled = props.disabled,
    };
}

fn titledCaption(
    src: std.lang.SourceLocation,
    title: []const u8,
    shown: types.Caption(Reading, label.Props),
    reading: Reading,
    tone: types.Tone,
) void {
    switch (shown) {
        .off => {},
        .custom => |region| region.draw(reading),
        .text, .with => {
            const row = layout.row(src, .{ .gap = 6 }, .{});
            defer row.deinit();
            label.draw(@src(), .{ .text = title, .tone = .muted }, .{});
            part.caption(@src(), shown, reading, tone, .{});
        },
    }
}

const gap = 4;
/// Border and padding around the face.
const rim = 3;

fn drawOptions(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) ?types.Source {
    const arena = dvui.currentWindow().arena();
    const ids = arena.alloc(dvui.Id, props.options.len) catch return null;
    const defaults: dvui.Options = .{ .role = .radio_group, .name = "Options" };
    var group = defaults.override(opts);
    group.tab_index = null;
    if (props.arrangement == .wrap) group.expand = .horizontal;

    const box = switch (props.arrangement) {
        .wrap => layout.row(src, .{ .wrap = true, .gap = gap, .line_gap = gap }, group),
        .row => layout.row(src, .{ .gap = gap }, group),
        .columns => layout.column(src, .{ .gap = gap }, group),
    };
    defer box.deinit();
    const columns = switch (props.arrangement) {
        .columns => |count| @max(1, count),
        .row, .wrap => @max(1, props.options.len),
    };

    const hovered = pointerInside(box.data());
    const entry = tabStop(props);
    var picked: ?Pick = null;
    var line: ?*layout.Flex = null;
    for (props.options, 0..) |option, i| {
        if (props.arrangement == .columns and i % columns == 0) {
            if (line) |done| done.deinit();
            line = layout.row(@src(), .{ .gap = gap }, .{ .id_extra = i });
        }
        const width = if (props.arrangement == .columns) columnWidth(props, i % columns, columns) else faceSize(props, option).w;
        const extra: dvui.Options = .{
            .id_extra = i,
            .tab_index = if (i == entry) opts.tab_index else 0,
            .label = .{ .text = option.label },
        };
        if (drawOption(@src(), props, i, width, hovered, &ids[i], extra)) |pick| picked = pick;
    }
    if (line) |done| done.deinit();

    const pick = picked orelse return null;
    if (pick.source == .keyboard) dvui.focusWidget(ids[pick.index], null, null);
    const id = props.options[pick.index].id;
    if (std.mem.eql(u8, id, props.value.*)) return null;
    props.value.* = id;
    dvui.refresh(null, @src(), null);
    return pick.source;
}

const Pick = struct { index: usize, source: types.Source };

fn drawOption(
    src: std.lang.SourceLocation,
    props: Props,
    index: usize,
    width: f32,
    group_hovered: bool,
    id: *dvui.Id,
    opts: dvui.Options,
) ?Pick {
    const option = props.options[index];
    const disabled = props.disabled or option.disabled;
    const checked = std.mem.eql(u8, option.id, props.value.*);
    const size = faceSize(props, option);
    const cell = layout.row(src, .{ .justify = .center, .cross = .center }, .{
        .id_extra = opts.id_extra,
        .padding = if (props.face == null) null else .all(rim + face_padding),
        .min_size_content = if (props.face == null) .{ .w = width + 2 * rim, .h = size.h + 2 * rim } else null,
    });
    defer cell.deinit();

    var button = opts;
    button.id_extra = null;
    button.role = .radio_button;
    // The control covers the padding too.
    const inset: f32 = if (props.face == null) 0 else rim + face_padding;
    const content = cell.wd.contentRect();
    button.rect = .{ .x = -inset, .y = -inset, .w = content.w + 2 * inset, .h = content.h + 2 * inset };
    var control: controls.Control = undefined;
    control.init(@src(), .{ .size = .{}, .disabled = disabled, .keys = .{ .activate = true, .travel = true } }, button);
    defer control.deinit();
    id.* = control.wd.id;

    var pick: ?Pick = null;
    while (control.next()) |input| switch (input) {
        .release => |pointer| if (control.contains(pointer)) {
            pick = .{ .index = index, .source = .pointer };
        },
        .key => |key| if (key.matchBind("activate")) {
            control.consume();
            pick = .{ .index = index, .source = .keyboard };
        } else if (key.mod == .none) if (neighbor(props.options, index, key.code)) |next| {
            control.consume();
            pick = .{ .index = next, .source = .keyboard };
        },
        else => {},
    };
    access.toggled(&control.wd, checked);

    const alpha = dvui.alpha(if (disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);
    const active = control.pressed();
    const ring = control.ring();
    const tokens = theme.current();
    const edge = if (active or ring)
        tokens.blue
    else if (checked)
        if (group_hovered and !disabled) tokens.paper else tokens.blue
    else
        tokens.line;
    const back = if (active or (checked and !ring)) tokens.blue else tokens.ink;
    const face = if (checked and !active) tokens.blue else tokens.ink;
    const color = if (active) tokens.blue else if (checked) tokens.ink else tokens.paper;

    const rs = control.wd.contentRectScale();
    const area = control.wd.contentRect().size();
    var painter: Painter = .init(rs);
    painter.rect(0, 0, area.w, area.h, back);
    painter.border(0, 0, area.w, area.h, 1, edge);
    painter.rect(rim, rim, area.w - 2 * rim, area.h - 2 * rim, face);

    if (props.face) |region| {
        painter.finish();
        region.draw(.{ .option = option, .checked = checked });
        return pick;
    }
    const coded: f32 = if (option.code) |code| codeWidth(code) + code_gap else 0;
    const inner = coded + text.body.width(option.label);
    const x = rim + (area.w - 2 * rim - inner) / 2;
    const y = (area.h - 13) / 2;
    if (option.code) |code| {
        const plate, const mark = if (active)
            .{ tokens.blue, tokens.ink }
        else if (checked)
            .{ tokens.ink, tokens.blue }
        else
            .{ tokens.ink, tokens.muted };
        painter.rect(x, (area.h - 17) / 2, codeWidth(code), 17, plate);
        painter.finish();
        text.paint(rs, code, x + 4, (area.h - 17) / 2 + 3, .{ .color = mark });
    } else painter.finish();
    text.paint(rs, option.label, x + coded, y, .{ .color = color, .dy = 1 });
    return pick;
}

const face_padding = 4;
const coded_padding = 6;
const coded_width = 74;
const code_gap = 6;

fn codeWidth(code: []const u8) f32 {
    return text.body.width(code) + 8;
}

/// The face of an option without its rim.
fn faceSize(props: Props, option: Option) dvui.Size {
    if (props.face != null) return .{};
    const width = text.body.width(option.label);
    const code = option.code orelse return .{ .w = width + 2 * face_padding, .h = 13 + 2 * face_padding };
    return .{
        .w = @max(coded_width, width + codeWidth(code) + code_gap + 2 * coded_padding),
        .h = 17 + 2 * coded_padding,
    };
}

fn columnWidth(props: Props, column: usize, columns: usize) f32 {
    var width: f32 = 0;
    var i = column;
    while (i < props.options.len) : (i += columns) width = @max(width, faceSize(props, props.options[i]).w);
    return width;
}

fn pointerInside(wd: *const dvui.WidgetData) bool {
    const mouse = dvui.currentWindow().mouse_pt;
    return wd.borderRectScale().r.contains(mouse) and dvui.clipGet().contains(mouse);
}

/// Tab reaches the selected option, or the first one that can be chosen.
fn tabStop(props: Props) ?usize {
    if (find(props.options, props.value.*)) |i| if (!props.options[i].disabled) return i;
    for (props.options, 0..) |option, i| if (!option.disabled) return i;
    return null;
}

fn find(options: []const Option, id: []const u8) ?usize {
    for (options, 0..) |option, i| if (std.mem.eql(u8, option.id, id)) return i;
    return null;
}

/// Where a navigation key leads, skipping disabled options and wrapping at the ends.
fn neighbor(options: []const Option, index: usize, code: dvui.enums.Key) ?usize {
    const count = options.len;
    var next, const step = switch (code) {
        .left, .up => .{ index + count - 1, count - 1 },
        .right, .down => .{ index + 1, @as(usize, 1) },
        .home => .{ 0, 1 },
        .end => .{ count - 1, count - 1 },
        else => return null,
    };
    for (0..count) |_| {
        if (!options[next % count].disabled) return next % count;
        next += step;
    }
    return null;
}

test "navigation wraps and skips disabled options" {
    const options = [_]Option{
        .{ .id = "a", .label = "A" },
        .{ .id = "b", .label = "B", .disabled = true },
        .{ .id = "c", .label = "C" },
    };
    try std.testing.expectEqual(2, neighbor(&options, 0, .right).?);
    try std.testing.expectEqual(2, neighbor(&options, 0, .left).?);
    try std.testing.expectEqual(0, neighbor(&options, 2, .right).?);
    try std.testing.expectEqual(0, neighbor(&options, 2, .home).?);
    try std.testing.expectEqual(null, neighbor(&options, 0, .a));
}

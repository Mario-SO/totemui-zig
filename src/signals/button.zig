//! A command.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const art = @import("../internal/art.zig");
const binding = @import("../readouts/binding.zig");
const frames = @import("../internal/frame.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../internal/layout.zig");
const live = @import("../readouts/live.zig");
const part = @import("../internal/part.zig");
const text = @import("../internal/text.zig");
const time = @import("../readouts/time.zig");
const value = @import("../readouts/value.zig");
const controls = @import("../internal/control.zig");
const Painter = @import("../internal/pixels.zig").Painter;

pub const Reading = struct { action: []const u8, disabled: bool };

pub const Om = struct {
    id: types.Caption(Reading, label.Props) = .off,
    binding: types.Part(Reading, binding.Props) = .off,
    activity: types.Part(Reading, live.Props) = .off,
    /// Where the command goes.
    target: union(enum) { off, text: []const u8, custom: types.Region(Reading) } = .off,
    /// How often it ran.
    count: union(enum) { off, value: f64, with: value.Props, custom: types.Region(Reading) } = .off,
    last_trigger: types.Part(Reading, time.Props) = .off,
};

pub const Props = struct {
    action: []const u8,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Result = struct {
    /// How the button was clicked this frame, if it was.
    clicked: ?types.Source,
    reading: Reading,
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    const reading: Reading = .{ .action = props.action, .disabled = props.disabled };
    var frame: frames.Frame(Reading) = .init(src, "Button", props.regions, reading, frames.outside(opts));
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = 6 }, .{});
    defer stack.deinit();

    switch (props.om.id) {
        .off => {},
        .text => |id| label.draw(@src(), .{ .text = id, .tone = .blue, .om = .{ .rule = true } }, .{}),
        .with, .custom => part.caption(@src(), props.om.id, reading, .blue, .{}),
    }
    const clicked = clicked: {
        const group = layout.row(@src(), .{ .gap = 8, .cross = .center }, .{});
        defer group.deinit();
        const clicked = drawFace(@src(), props, frames.inside(opts, props.action));
        if (props.om.binding != .off) {
            const lifted = layout.row(@src(), .{}, .{ .padding = .{ .h = 1 } });
            defer lifted.deinit();
            if (part.resolve(props.om.binding, reading)) |shown| binding.draw(@src(), shown, .{});
        }
        break :clicked clicked;
    };
    if (part.resolve(props.om.activity, reading)) |shown| live.draw(@src(), shown, .{});
    switch (props.om.target) {
        .off => {},
        .text => |target| drawTarget(@src(), target),
        .custom => |region| region.draw(reading),
    }
    switch (props.om.count) {
        .off => {},
        .custom => |region| region.draw(reading),
        .value, .with => {
            const row = layout.row(@src(), .{ .gap = 6, .cross = .center }, .{});
            defer row.deinit();
            label.draw(@src(), .{ .text = "HITS", .tone = .muted }, .{});
            value.draw(@src(), switch (props.om.count) {
                .value => |count| .{ .value = .{ .number = count } },
                .with => |shown| shown,
                else => unreachable,
            }, .{});
        },
    }
    if (part.resolve(props.om.last_trigger, reading)) |shown| {
        const row = layout.row(@src(), .{ .gap = 6, .cross = .center }, .{});
        defer row.deinit();
        label.draw(@src(), .{ .text = "LAST", .tone = .muted }, .{});
        time.draw(@src(), shown, .{});
    }
    return .{ .clicked = clicked, .reading = reading };
}

// The face is a pair of brackets around the action, inside a 3px margin that takes the focus ring.
const margin = 3;
const pad_x = 6;
const face_height = 21;
const bracket_width = 6;
const text_x = margin + pad_x + bracket_width + 8;

fn drawFace(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) ?types.Source {
    const text_width = text.body.width(props.action);
    const width = 2 * text_x + text_width;
    var control: controls.Control = undefined;
    control.init(src, .{
        .size = .{ .w = width, .h = face_height + 2 * margin },
        .disabled = props.disabled,
    }, opts);
    defer control.deinit();
    const clicked = control.click();

    const active = control.pressed();
    const hot = control.hot();
    const tokens = theme.current();
    const background, const bracket, const color = if (active)
        .{ tokens.pink, tokens.ink, tokens.ink }
    else if (hot)
        .{ tokens.panel, tokens.paper, tokens.pink }
    else
        .{ null, tokens.pink, tokens.paper };
    const alpha = dvui.alpha(if (props.disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);

    const rs = control.wd.contentRectScale();
    var painter: Painter = .init(rs);
    if (background) |fill| painter.rect(margin, margin, width - 2 * margin, face_height, fill);
    // A press moves the content down by a pixel.
    const y: f32 = if (active) 1 else 0;
    painter.art(art.bracket_open, margin + pad_x, 6 + y, bracket);
    painter.art(art.bracket_close, text_x + text_width + 8, 6 + y, bracket);
    control.drawRing(&painter, .pink);
    painter.finish();
    text.paint(rs, props.action, text_x, 7 + y, .{ .color = color, .dy = 1 });
    return clicked;
}

fn drawTarget(src: std.lang.SourceLocation, target: []const u8) void {
    const width = @max(61, text.body.width(target) + 6);
    var wd: dvui.WidgetData = .init(src, .{}, .{
        .name = "Button target",
        .role = .label,
        .label = .{ .text = target },
        .min_size_content = .{ .w = 16 + width + 1, .h = 28 },
    });
    wd.register();
    const rs = wd.contentRectScale();
    var painter: Painter = .init(rs);
    painter.rect(16, 0, width, 15, theme.current().ink);
    painter.border(16, 0, width, 15, 1, theme.tone(.muted));
    painter.finish();
    text.paint(rs, target, 16 + 3, 1, .{ .color = theme.tone(.paper), .line = 11 });
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

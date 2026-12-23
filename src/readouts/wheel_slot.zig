//! The name of a direction on a wheel.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const glyph = @import("../internal/glyph.zig");
const text = @import("../internal/text.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const State = enum { selected, idle };
pub const Edge = enum { square, notched };

pub const Reading = struct {
    label: []const u8,
    state: State,
    edge: Edge,
    pinned: bool,
};

pub const Om = struct { pinned: bool = false };

pub const Props = struct {
    label: []const u8,
    state: State = .selected,
    edge: Edge = .square,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const height = 15;
const pad = 2;
const gap = 2;
const pin = 5;
const notch = 2;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{
        .label = props.label,
        .state = props.state,
        .edge = props.edge,
        .pinned = props.om.pinned,
    };
    var frame: Frame(Reading) = .init(src, "WheelSlot", props.regions, reading, opts);
    defer frame.deinit();

    const tokens = theme.current();
    // An idle slot adds a border and gives a pixel of padding back.
    const border: f32, const after: f32 = if (props.state == .idle) .{ 1, 1 } else .{ 0, 2 };
    const end = border + pad + text.body.width(props.label);
    const width = end + (if (props.om.pinned) gap + pin else @as(f32, 0)) + after + border;
    var wd: dvui.WidgetData = .init(@src(), .{}, .{
        .name = "Slot",
        .role = .label,
        .label = .{ .text = props.label },
        .min_size_content = .{ .w = width, .h = height },
    });
    wd.register();
    const rs = wd.contentRectScale();
    var painter: Painter = .init(rs);
    painter.rect(0, 0, width, height, if (props.state == .idle) tokens.ink else tokens.paper);
    painter.border(0, 0, width, height, border, tokens.muted);
    // The notch is ink beside the slot. It shows over something lit.
    if (props.edge == .notched) painter.rect(width + 2, 0, notch, notch, tokens.ink);
    painter.finish();
    text.paint(rs, props.label, border + pad, border, .{
        .color = if (props.state == .idle) tokens.paper else tokens.ink,
        .line = 11,
        .dy = 1,
    });
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
    if (props.om.pinned) drawPin(@src(), .{ .x = wd.rect.x + end + gap, .y = wd.rect.y + border, .w = pin, .h = pin });
}

fn drawPin(src: std.lang.SourceLocation, rect: dvui.Rect) void {
    var wd = glyph.place(src, rect.size(), .{ .rect = rect, .role = .image, .label = .{ .text = "Pinned" } });
    var painter: Painter = .init(wd.contentRectScale());
    painter.rect(0, 0, pin, pin, theme.tone(.pink));
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

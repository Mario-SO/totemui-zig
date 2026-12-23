//! A short caption, with an optional rule and identifier.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const text = @import("../internal/text.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const Reading = struct { text: []const u8, tone: types.Tone };

pub const Om = struct {
    /// A bar in the label's tone, ahead of everything.
    rule: bool = false,
    id: ?[]const u8 = null,
};

pub const Props = struct {
    text: []const u8,
    /// Null is paper, unless a parent component has a better default.
    tone: ?types.Tone = null,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const gap = 4;
const rule_width = 2;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .text = props.text, .tone = props.tone orelse .paper };
    var frame: Frame(Reading) = .init(src, "Label", props.regions, reading, opts);
    defer frame.deinit();

    const rule: f32 = if (props.om.rule) rule_width + gap else 0;
    const id = props.om.id orelse "";
    const id_width: f32 = if (props.om.id != null) text.body.width(id) + gap else 0;

    var wd: dvui.WidgetData = .init(@src(), .{}, .{
        .name = "Label text",
        .role = .label,
        .label = .{ .text = props.text },
        .min_size_content = .{ .w = rule + id_width + text.body.width(props.text), .h = 13 },
    });
    wd.register();
    const rs = wd.contentRectScale();
    const color = theme.tone(reading.tone);
    if (props.om.rule) {
        var painter: Painter = .init(rs);
        painter.rect(0, 0, rule_width, 13, color);
        painter.finish();
    }
    text.paint(rs, id, rule, 0, .{ .color = theme.tone(.muted), .dy = 1 });
    text.paint(rs, props.text, rule + id_width, 0, .{ .color = color, .dy = 1 });
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

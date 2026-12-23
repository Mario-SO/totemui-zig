//! A frequency on a leader line, for a band or a channel.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const text = @import("../internal/text.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const State = enum { selected, idle, live };

pub const Reading = struct { frequency: []const u8, state: State };

pub const Om = struct { leader: bool = true };

pub const Props = struct {
    frequency: []const u8,
    state: State = .selected,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const leader_x = 11;
/// The plate keeps its place when the leader is off.
const plate_x = 16;
const plate_min_width = 53;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .frequency = props.frequency, .state = props.state };
    var frame: Frame(Reading) = .init(src, "FrequencyTag", props.regions, reading, opts);
    defer frame.deinit();

    const tokens = theme.current();
    const border: f32 = if (props.state == .selected) 0 else 1;
    const width = @max(plate_min_width, text.body.width(props.frequency) + 2 + 2 * border);
    const height: f32 = if (props.state == .selected) 14 else 15;
    var wd: dvui.WidgetData = .init(@src(), .{}, .{
        .name = "Frequency",
        .role = .label,
        .label = .{ .text = props.frequency },
        .min_size_content = .{ .w = plate_x + width + 1, .h = height },
    });
    wd.register();
    const fill, const edge, const color = switch (props.state) {
        .selected => .{ tokens.paper, tokens.paper, tokens.ink },
        .idle => .{ tokens.ink, tokens.muted, tokens.paper },
        .live => .{ tokens.ink, tokens.green, tokens.green },
    };
    const rs = wd.contentRectScale();
    var painter: Painter = .init(rs);
    if (props.om.leader) painter.rect(leader_x, 0, 1, height, tokens.muted);
    painter.rect(plate_x, 0, width, height, fill);
    painter.border(plate_x, 0, width, height, border, edge);
    painter.finish();
    text.paint(rs, props.frequency, plate_x + 2 + border, border, .{ .color = color });
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

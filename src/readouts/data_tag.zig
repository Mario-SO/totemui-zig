//! A name and a value on a leader line, for something on a plot.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const layout = @import("../internal/layout.zig");
const number = @import("../internal/number.zig");
const text = @import("../internal/text.zig");
const value = @import("value.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const State = enum { selected, idle, pinned };
pub const Content = value.Content;

pub const Reading = struct {
    title: []const u8,
    value: ?Content,
    state: State,
};

pub const Om = struct {
    /// `.on` prints the value, if there is one.
    value: union(enum) { off, on, custom: types.Region(Reading) } = .on,
    leader: bool = true,
};

pub const Props = struct {
    title: []const u8,
    value: ?Content = null,
    state: State = .selected,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const leader_x = 9;
const content_x = 16;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .title = props.title, .value = props.value, .state = props.state };
    var frame: Frame(Reading) = .init(src, "DataTag", props.regions, reading, opts);
    defer frame.deinit();

    // A selected title has no border, and makes up for it on the right.
    const after: f32 = if (props.state == .selected) 3 else 1;
    const tag = layout.row(@src(), .{}, .{ .padding = .{ .x = if (props.om.leader) content_x else 0, .w = after } });
    defer tag.deinit();
    if (props.om.leader) {
        var painter: Painter = .init(tag.wd.borderRectScale());
        painter.rect(leader_x, 0, 1, tag.wd.borderRect().h, theme.tone(.muted));
        painter.finish();
    }
    const content = layout.column(@src(), .{}, .{});
    defer content.deinit();
    drawTitle(@src(), props);
    switch (props.om.value) {
        .off => {},
        .on => if (props.value) |shown| text.draw(@src(), switch (shown) {
            .number => |amount| number.text(null, amount),
            .text => |string| string,
        }, .{ .line = 11, .color = theme.tone(.paper) }, .{ .padding = .{ .y = 1, .h = 1 } }),
        .custom => |region| region.draw(reading),
    }
}

fn drawTitle(src: std.lang.SourceLocation, props: Props) void {
    const tokens = theme.current();
    const border: f32 = if (props.state == .selected) 0 else 1;
    const width = text.body.width(props.title) + 3 + 2 * border;
    const height = 13 + 2 * border;
    var wd: dvui.WidgetData = .init(src, .{}, .{
        .name = "Data tag title",
        .role = .label,
        .label = .{ .text = props.title },
        .min_size_content = .{ .w = width, .h = height },
    });
    wd.register();
    const fill, const edge, const color = switch (props.state) {
        .selected => .{ tokens.paper, tokens.paper, tokens.ink },
        .idle => .{ tokens.ink, tokens.muted, tokens.paper },
        .pinned => .{ tokens.ink, tokens.pink, tokens.pink },
    };
    const rs = wd.contentRectScale();
    var painter: Painter = .init(rs);
    painter.rect(0, 0, width, height, fill);
    painter.border(0, 0, width, height, border, edge);
    painter.finish();
    text.paint(rs, props.title, 2 + border, 1 + border, .{ .color = color, .line = 11 });
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

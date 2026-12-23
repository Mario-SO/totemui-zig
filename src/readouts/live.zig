//! Whether a feed is running.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const text = @import("../internal/text.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const State = enum { live, held, offline };
pub const Reading = struct { state: State };
pub const Om = struct { word: bool = true };

pub const Props = struct {
    state: State,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const strip_width = 96;
const word_width = 32;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    var frame: Frame(Reading) = .init(src, "Live", props.regions, .{ .state = props.state }, opts);
    defer frame.deinit();

    var wd: dvui.WidgetData = .init(@src(), .{}, .{
        .name = "Live strip",
        .role = .image,
        .label = .{ .text = @tagName(props.state) },
        .min_size_content = .{ .w = strip_width + if (props.om.word) @as(f32, 4 + word_width) else 0, .h = 15 },
    });
    wd.register();
    const rs = wd.contentRectScale();
    const strip = theme.tone(.muted);
    var painter: Painter = .init(rs);
    // A checkerboard of 2px cells.
    var row: i32 = 0;
    while (row < 6) : (row += 1) {
        var column: i32 = @mod(row + 1, 2);
        while (column < strip_width / 2) : (column += 2) {
            painter.rect(2 * column, 1 + 2 * row, 2, 2, if (props.state == .held) strip else theme.current().line);
        }
    }
    painter.finish();
    if (props.om.word) text.paint(rs, switch (props.state) {
        .live => "LIVE",
        .held => "HOLD",
        .offline => "IDLE",
    }, strip_width + 4, 0, .{
        .color = theme.tone(switch (props.state) {
            .live => .red,
            .held => .pink,
            .offline => .muted,
        }),
        .dy = 1,
    });
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

//! Where time is now, with the moment behind it dithered.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const contract = @import("../internal/contract.zig");
const frames = @import("../internal/frame.zig");
const range = @import("../internal/range.zig");
const text = @import("../internal/text.zig");
const Painter = @import("../internal/pixels.zig").Painter;

/// An overlay is only the cursor and its dither, to lay over a plot.
pub const Treatment = enum { checker, solid, overlay };

pub const Reading = struct { treatment: Treatment };

pub const Om = struct {
    /// The word NOW beside the cursor.
    now: bool = true,
};

pub const Props = struct {
    treatment: Treatment = .checker,
    /// Height of an overlay in whole pixels. Null is 80, or the height of the plot that owns it.
    height: ?f64 = null,
    /// The side of the cursor that says NOW. Null is after it, unless a plot has no room there.
    side: ?Side = null,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Side = enum { before, after };

/// Width of the dither behind the cursor, and so the cursor's place in an overlay.
pub const wake = 24;
const cell = 2;
const tag_width = 28;
const tag_gap = 4;

const Shape = struct { width: i32, height: i32, cursor: i32 };

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .treatment = props.treatment };
    var frame: frames.Frame(Reading) = .init(src, "Playhead", props.regions, reading, frames.outside(opts));
    defer frame.deinit();

    const shape: Shape = switch (props.treatment) {
        .checker, .solid => .{ .width = 144, .height = 56, .cursor = 79 },
        .overlay => .{
            .width = 56,
            .height = contract.check("playhead", range.pixels(props.height orelse 80, 3)),
            .cursor = wake,
        },
    };
    const defaults: dvui.Options = .{
        .name = "Playhead cursor",
        .role = if (props.om.now) .label else .none,
        .min_size_content = .{ .w = @floatFromInt(shape.width), .h = @floatFromInt(shape.height) },
    };
    var wd: dvui.WidgetData = .init(@src(), .{}, defaults.override(frames.inside(opts, "NOW")));
    wd.register();
    const rs = wd.contentRectScale();
    const tokens = theme.current();
    var painter: Painter = .init(rs);
    if (props.treatment != .solid) paintWake(&painter, shape.cursor, shape.height);
    paintCursor(&painter, shape.cursor, shape.height);
    if (props.treatment != .overlay) painter.rect(0, shape.height - 1, shape.width, 1, tokens.line);
    if (props.om.now) {
        const x = switch (props.side orelse .after) {
            .after => shape.cursor + tag_gap,
            .before => shape.cursor - tag_gap - tag_width,
        };
        painter.rect(x, 2, tag_width, 13, tokens.green);
        painter.finish();
        text.paint(rs, "NOW", @floatFromInt(x + 2), 2, .{ .color = tokens.ink });
    } else painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

/// Dither the time just before `x`, in cells of two pixels.
pub fn paintWake(painter: *Painter, x: i32, height: i32) void {
    const line = theme.current().line;
    var row: i32 = 0;
    while (row * cell < height) : (row += 1) {
        var column = @mod(row + 1, 2);
        while (column * cell < wake) : (column += 2) {
            painter.rect(x - wake + column * cell, row * cell, cell, @min(cell, height - row * cell), line);
        }
    }
}

/// A hairline with a cap, centered on `x`.
pub fn paintCursor(painter: *Painter, x: i32, height: i32) void {
    const paper = theme.tone(.paper);
    painter.rect(x, 0, 1, height, paper);
    painter.rect(x - 2, 0, 5, 3, paper);
}

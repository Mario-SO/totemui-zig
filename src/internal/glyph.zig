//! One-color pixel art as a widget: the art supplies the shape and the caller a color.
const std = @import("std");
const dvui = @import("dvui");
const Art = @import("../kit/art.zig").Art;
const Painter = @import("../kit/pixels.zig").Painter;

pub fn draw(src: std.lang.SourceLocation, picture: Art, color: dvui.Color, opts: dvui.Options) void {
    var wd = place(src, .{ .w = picture.width, .h = picture.height }, opts);
    var painter: Painter = .init(wd.contentRectScale());
    painter.art(picture, 0, 0, color);
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

/// Reserve room for a drawing of a known size. Paint into `contentRectScale()`, then call
/// `minSizeSetAndRefresh` and `minSizeReportToParent`.
pub fn place(src: std.lang.SourceLocation, size: dvui.Size, opts: dvui.Options) dvui.WidgetData {
    const defaults: dvui.Options = .{ .name = "Glyph", .min_size_content = size };
    var wd: dvui.WidgetData = .init(src, .{}, defaults.override(opts));
    wd.register();
    return wd;
}

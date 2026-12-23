//! Up to three lines about something, behind a bracket.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const layout = @import("../internal/layout.zig");
const text = @import("../internal/text.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const Accent = enum {
    neutral,
    signal,
    secondary,

    fn tone(accent: Accent) types.Tone {
        return switch (accent) {
            .neutral => .paper,
            .signal => .blue,
            .secondary => .pink,
        };
    }
};

pub const Lines = struct {
    first: []const u8,
    second: []const u8,
    third: ?[]const u8 = null,
};

pub const Reading = struct { lines: Lines, accent: Accent };

pub const Om = struct {
    /// `.on` prints the third line, if there is one.
    third: union(enum) { off, on, custom: types.Region(Reading) } = .on,
};

pub const Props = struct {
    lines: Lines,
    /// The color of the bracket and the first line.
    accent: Accent = .neutral,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const indent = 8;
const min_width = 72;
const min_height = 56;
const bracket_width = 4;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .lines = props.lines, .accent = props.accent };
    var frame: Frame(Reading) = .init(src, "Callout", props.regions, reading, opts);
    defer frame.deinit();

    const color = theme.tone(props.accent.tone());
    const callout = layout.column(@src(), .{}, .{
        .padding = .{ .x = indent },
        .min_size_content = .{ .w = min_width - indent, .h = min_height },
    });
    defer callout.deinit();
    const height = callout.wd.borderRect().h;
    var painter: Painter = .init(callout.wd.borderRectScale());
    painter.rect(0, 0, 1, height, color);
    painter.rect(0, 0, bracket_width, 1, color);
    painter.rect(0, height - 1, bracket_width, 1, color);
    painter.finish();

    const plain: text.Style = .{ .color = theme.tone(.paper) };
    text.draw(@src(), props.lines.first, .{ .color = color }, .{});
    text.draw(@src(), props.lines.second, plain, .{});
    switch (props.om.third) {
        .off => {},
        .on => if (props.lines.third) |third| text.draw(@src(), third, plain, .{}),
        .custom => |region| region.draw(reading),
    }
}

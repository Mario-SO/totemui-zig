//! The four keys of a face, and what they do.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const fit = @import("../internal/fit.zig");
const keycap = @import("../internal/keycap.zig");
const layout = @import("../internal/layout.zig");
const text = @import("../internal/text.zig");
const Frame = @import("../internal/frame.zig").Frame;

pub const Layout = enum {
    /// Title, keys and a line that names their actions.
    legend,
    /// Bare keys, edge to edge.
    keys,
    /// The same, with the letters a pixel to the left.
    @"inline",
};

pub const Key = struct { key: []const u8, action: []const u8, face: types.Face };

pub const Reading = struct {
    keys: []const Key,
    layout: Layout,
    title: ?[]const u8,
};

pub const Props = struct {
    keys: []const Key,
    layout: Layout = .legend,
    /// Shown by the legend layout only.
    title: ?[]const u8 = null,
    /// Width of the legend layout. Null fits its content on one line. With `.expand = .horizontal`
    /// it shrinks to the parent's.
    width: ?f32 = 274,
    /// Move the letters a pixel to the left. Null follows the layout, unless a parent component has
    /// a better default.
    shifted: ?bool = null,
    regions: types.Regions(Reading) = .{},
};

const gap = 4;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .keys = props.keys, .layout = props.layout, .title = props.title };
    const expanded = props.layout == .legend;
    var frame: Frame(Reading) = .init(src, "FaceKeys", props.regions, reading, if (expanded) fit.shell(opts) else opts);
    defer frame.deinit();
    const legend = legendOf(dvui.currentWindow().arena(), props.keys) catch "";
    if (!expanded) return drawKeys(@src(), props, null, .{ .role = .group, .label = .{ .text = legend } });

    const title_width = if (props.title) |title| text.body.width(title) + 2 * title_pad else 0;
    const line = title_width + (if (props.title != null) @as(f32, gap) else 0) + keysWidth(props);
    const width = fit.width(props.width orelse @max(line, text.body.width(legend)), opts);
    const stack = layout.column(@src(), .{ .gap = 6 }, .{
        .min_size_content = .width(width),
        .max_size_content = .width(width),
    });
    defer stack.deinit();
    {
        const row = layout.row(@src(), .{ .gap = gap, .line_gap = gap, .cross = .center, .wrap = true }, .{ .expand = .horizontal });
        defer row.deinit();
        if (props.title) |title| text.draw(@src(), title, .{
            .color = theme.current().ink,
            .background = theme.tone(.paper),
        }, .{ .padding = .{ .x = title_pad, .w = title_pad, .h = 1 } });
        // The legend already names every key.
        drawKeys(@src(), props, width, .{ .role = .none });
    }
    if (legend.len > 0) text.paragraph(@src(), legend, .{ .color = theme.tone(.muted), .line = 15 }, .{});
}

const title_pad = 2;

fn drawKeys(src: std.lang.SourceLocation, props: Props, limit: ?f32, opts: dvui.Options) void {
    const shifted = props.shifted orelse (props.layout != .keys);
    var outer = opts;
    const wrap = limit != null and keysWidth(props) > limit.?;
    if (wrap) outer.min_size_content = .width(limit.?);
    const row = layout.row(src, .{ .wrap = wrap }, outer);
    defer row.deinit();
    for (props.keys, 0..) |key, i| keycap.draw(@src(), key.key, key.face, .{
        .id_extra = i,
        .padding = if (shifted) .{ .x = 6, .y = 5, .w = 8, .h = 4 } else null,
    });
}

fn keysWidth(props: Props) f32 {
    var width: f32 = 0;
    for (props.keys) |key| width += text.body.width(key.key) + 14;
    return width;
}

/// `J CONFIRM · I LIVE`
fn legendOf(arena: std.mem.Allocator, keys: []const Key) std.mem.Allocator.Error![]const u8 {
    var legend: std.ArrayList(u8) = .empty;
    for (keys, 0..) |key, i| {
        if (i > 0) try legend.appendSlice(arena, " · ");
        try legend.appendSlice(arena, key.key);
        try legend.append(arena, ' ');
        try legend.appendSlice(arena, key.action);
    }
    return legend.items;
}

test "the legend names every key" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const keys = [_]Key{
        .{ .key = "J", .action = "CONFIRM", .face = .blue },
        .{ .key = "K", .action = "PIN", .face = .pink },
    };
    try std.testing.expectEqualStrings("J CONFIRM · K PIN", try legendOf(arena.allocator(), &keys));
    try std.testing.expectEqualStrings("", try legendOf(arena.allocator(), &.{}));
}

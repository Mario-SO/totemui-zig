//! The settings of a view: its palette, its motion and its variants.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const layout = @import("../internal/layout.zig");
const text = @import("../internal/text.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const Layout = enum { panel, @"inline" };

pub const Reading = struct {
    palette: []const u8,
    motion: []const u8,
    variants: []const u8,
    layout: Layout,
};

pub const Props = struct {
    palette: []const u8,
    motion: []const u8,
    variants: []const u8,
    /// A control that takes the place of the motion text.
    motion_control: ?types.Region(Reading) = null,
    layout: Layout = .panel,
    regions: types.Regions(Reading) = .{},
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{
        .palette = props.palette,
        .motion = props.motion,
        .variants = props.variants,
        .layout = props.layout,
    };
    var frame: Frame(Reading) = .init(src, "Controls", props.regions, reading, opts);
    defer frame.deinit();
    switch (props.layout) {
        .panel => drawPanel(@src(), props, reading, opts.expand),
        .@"inline" => drawInline(@src(), props, reading),
    }
}

fn drawInline(src: std.lang.SourceLocation, props: Props, reading: Reading) void {
    // The line keeps its height, even around a taller control.
    const row = layout.row(src, .{ .gap = 4 }, .{
        .padding = .{ .y = 1 },
        .min_size_content = .height(14),
        .max_size_content = .height(14),
    });
    defer row.deinit();
    inline for (.{ props.palette, props.variants }, .{ 59, 35 }, 0..) |string, width, i| {
        text.draw(@src(), string, .{ .color = theme.tone(.muted) }, .{
            .id_extra = i,
            .min_size_content = .{ .w = @max(width, text.body.width(string)), .h = 13 },
        });
    }
    const motion = layout.row(@src(), .{}, .{ .min_size_content = .width(48) });
    defer motion.deinit();
    drawMotion(props, reading);
}

fn drawMotion(props: Props, reading: Reading) void {
    if (props.motion_control) |control| return control.draw(reading);
    text.draw(@src(), props.motion, .{ .color = theme.tone(.muted) }, .{});
}

/// Border and padding of the panel.
const rim = 1 + 4;
const least_width = 180;

fn drawPanel(src: std.lang.SourceLocation, props: Props, reading: Reading, expand: ?dvui.Options.Expand) void {
    const panel = layout.column(src, .{}, .{
        .expand = expand,
        .padding = .all(rim),
        .margin = .{ .h = 1 },
        .min_size_content = .width(least_width - 2 * rim),
    });
    defer panel.deinit();
    const size = panel.wd.borderRect().size();
    var painter: Painter = .init(panel.wd.borderRectScale());
    painter.rect(0, 0, size.w, size.h, theme.current().ink);
    painter.border(0, 0, size.w, size.h, 1, theme.current().line);
    painter.finish();
    text.draw(@src(), "CTRL", .{
        .line = 11,
        .color = theme.current().ink,
        .background = theme.tone(.paper),
    }, .{ .expand = .horizontal, .padding = .{ .x = 2, .y = 1, .w = 2, .h = 1 } });

    for ([_][]const u8{ "Palette", "Motion", "Variants" }, 0..) |title, i| {
        const last = i == 2;
        // The value sits a pixel low in its box: 9px of padding over it and 6px under it.
        const group = layout.column(@src(), .{}, .{
            .id_extra = i,
            .expand = .horizontal,
            .margin = .{ .y = if (last) 10 else 11 },
            .padding = .{ .x = 5, .y = 1 + 9 + 1, .w = 5, .h = 6 },
            .role = .group,
            .label = .{ .text = title },
        });
        defer group.deinit();
        drawTitle(group, title, if (last) -6 else -7);
        switch (i) {
            0 => text.draw(@src(), props.palette, .{ .color = theme.tone(.muted) }, .{}),
            1 => drawMotion(props, reading),
            else => text.draw(@src(), props.variants, .{ .color = theme.tone(.muted) }, .{}),
        }
    }
}

/// A box with its title in the top border.
fn drawTitle(group: *layout.Flex, title: []const u8, y: f32) void {
    const rs = group.wd.borderRectScale();
    const size = group.wd.borderRect().size();
    var painter: Painter = .init(rs);
    painter.border(0, 0, size.w, size.h, 1, theme.current().line);
    painter.rect(5, y, text.body.width(title) + 4, 13, theme.current().ink);
    painter.finish();
    text.paint(rs, title, 5 + 2, y, .{ .color = theme.tone(.muted), .line = 15 });
}

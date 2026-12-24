//! A titled box around other components.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const layout = @import("../internal/layout.zig");
const text = @import("../internal/text.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const TitleStyle = enum { tab, caption };

pub const Reading = struct { title: []const u8, title_style: TitleStyle };

pub const Om = struct {
    /// What is in the panel. A custom region takes the place of the children.
    content: union(enum) { off, on, custom: types.Region(Reading) } = .on,
};

pub const Props = struct {
    title: []const u8,
    title_style: TitleStyle = .tab,
    /// Stretch the title across the whole panel.
    title_fills: bool = false,
    /// Space around the content.
    margin: dvui.Rect = .{ .x = 2, .y = 4, .w = 2, .h = 2 },
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const least: dvui.Size = .{ .w = 128, .h = 56 };
/// Border and padding.
const rim = 1 + 1;

/// Open a panel. Whatever is drawn before `deinit` goes inside it, in a column:
///
///     const panel = totemui.panel(@src(), .{ .title = "PAN" }, .{});
///     defer panel.deinit();
///     if (panel.filled) totemui.value(@src(), .{ .value = .{ .number = 24 } }, .{});
pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) *Panel {
    const panel = dvui.widgetAlloc(Panel);
    panel.init(src, props, opts);
    return panel;
}

pub const Panel = struct {
    frame: Frame(Reading),
    box: *layout.Flex,
    content: *layout.Flex,
    /// Whether to draw children: false when `om.content` hides or replaces them.
    filled: bool,

    fn init(self: *Panel, src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
        const reading: Reading = .{ .title = props.title, .title_style = props.title_style };
        self.frame = .init(src, "Panel", props.regions, reading, opts);
        self.box = layout.column(@src(), .{}, .{
            .expand = opts.expand,
            .padding = .all(rim),
            .min_size_content = .{ .w = least.w - 2 * rim, .h = least.h - 2 * rim },
        });
        const size = self.box.wd.borderRect().size();
        var painter: Painter = .init(self.box.wd.borderRectScale());
        painter.rect(0, 0, size.w, size.h, theme.current().ink);
        painter.border(0, 0, size.w, size.h, 1, theme.current().line);
        painter.finish();

        const tab = props.title_style == .tab;
        text.draw(@src(), props.title, .{
            .line = 11,
            .color = if (tab) theme.current().ink else theme.tone(.muted),
            .background = if (tab) theme.tone(.paper) else null,
        }, .{
            .padding = if (tab) .{ .x = 2, .y = 1, .w = 2, .h = 1 } else .{ .y = 1, .h = 1 },
            .expand = if (props.title_fills) .horizontal else null,
        });
        self.content = layout.column(@src(), .{}, .{
            .expand = .both,
            .margin = props.margin,
        });
        self.filled = props.om.content == .on;
        if (props.om.content == .custom) props.om.content.custom.draw(reading);
    }

    pub fn deinit(self: *Panel) void {
        defer if (dvui.widgetIsAllocated(self)) dvui.widgetFree(self);
        self.content.deinit();
        self.box.deinit();
        self.frame.deinit();
    }
};

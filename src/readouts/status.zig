//! A list of parameters, with the rate and depth of the stream under it.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const chip = @import("chip.zig");
const layout = @import("../internal/layout.zig");
const part = @import("../internal/part.zig");
const text = @import("../internal/text.zig");
const value = @import("value.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const Item = struct { label: []const u8, value: value.Content };

pub const Reading = struct {
    items: []const Item,
    treatment: value.Treatment,
};

pub const Footer = struct { rate: value.Content, depth: value.Content };

pub const Om = struct {
    footer: types.Part(Reading, Footer) = .off,
};

pub const Props = struct {
    items: []const Item,
    treatment: value.Treatment = .inverse,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const least_width = 144;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .items = props.items, .treatment = props.treatment };
    var frame: Frame(Reading) = .init(src, "Status", props.regions, reading, opts);
    defer frame.deinit();
    const stack = layout.column(@src(), .{}, .{ .expand = opts.expand, .min_size_content = .width(least_width) });
    defer stack.deinit();
    {
        const parameters = layout.column(@src(), .{ .gap = 2 }, .{ .expand = .horizontal });
        defer parameters.deinit();
        for (props.items, 0..) |item, i| chip.draw(@src(), .{
            .label = item.label,
            .value = item.value,
            .treatment = props.treatment,
        }, .{ .id_extra = i, .expand = .horizontal });
    }
    if (props.om.footer == .off) return;

    // A line, 5px of air, the text, and 2px under it.
    const footer = layout.column(@src(), .{ .gap = 1 }, .{
        .expand = .horizontal,
        .margin = .{ .y = 4 },
        .padding = .{ .y = 1 + 5, .h = 2 },
    });
    defer footer.deinit();
    var painter: Painter = .init(footer.wd.borderRectScale());
    painter.rect(0, 0, footer.wd.borderRect().w, 1, theme.current().line);
    painter.finish();
    if (part.resolve(props.om.footer, reading)) |shown| {
        const arena = dvui.currentWindow().arena();
        const rate = arena.print("RATE:{s}", .{shown.rate.string(null)}) catch "";
        text.draw(@src(), rate, .{ .color = theme.tone(.green) }, .{});
        const depth = arena.print("DEPTH:{s}", .{shown.depth.string(null)}) catch "";
        text.draw(@src(), depth, .{ .color = theme.tone(.muted) }, .{});
    }
}

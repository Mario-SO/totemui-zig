//! How much of a total is used, and how much is left.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const layout = @import("../internal/layout.zig");
const number = @import("../internal/number.zig");
const part = @import("../internal/part.zig");
const text = @import("../internal/text.zig");
const value = @import("value.zig");
const Frame = @import("../internal/frame.zig").Frame;

pub const Layout = enum { @"inline", stacked };

pub const Reading = struct {
    current: f64,
    total: f64,
    remaining: f64,
    layout: Layout,
};

pub const ValueProps = types.Owned(value.Props, &.{"value"});

pub const Om = struct {
    remaining: types.Part(Reading, ValueProps) = .off,
};

pub const Props = struct {
    current: f64,
    total: f64,
    layout: Layout = .@"inline",
    format: ?number.Format = null,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},

    fn read(props: Props) Reading {
        return .{
            .current = props.current,
            .total = props.total,
            .remaining = props.total - props.current,
            .layout = props.layout,
        };
    }
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading = props.read();
    var frame: Frame(Reading) = .init(src, "Counter", props.regions, reading, opts);
    defer frame.deinit();

    const stacked = props.layout == .stacked;
    const stack = if (stacked)
        layout.column(@src(), .{ .gap = 4 }, .{})
    else
        layout.row(@src(), .{ .gap = 12, .cross = .center }, .{});
    defer stack.deinit();
    {
        const count = if (stacked)
            layout.column(@src(), .{ .cross = .end }, .{})
        else
            layout.row(@src(), .{ .gap = 2, .cross = .center }, .{});
        defer count.deinit();
        plain(@src(), props, props.current);
        const total = layout.row(@src(), .{ .gap = 2, .cross = .center }, .{});
        defer total.deinit();
        word(@src(), "/");
        plain(@src(), props, props.total);
    }
    if (props.om.remaining == .off) return;
    const remaining = layout.row(@src(), .{ .gap = 4, .cross = .center }, .{
        .padding = if (stacked) .{ .h = 1 } else null,
    });
    defer remaining.deinit();
    if (part.resolve(props.om.remaining, reading)) |shown| {
        var left = types.complete(value.Props, shown, .{ .value = value.Content{ .number = reading.remaining } });
        left.treatment = left.treatment orelse .plain;
        left.format = left.format orelse props.format;
        value.draw(@src(), left, .{});
        word(@src(), "REMAINING");
    }
}

fn plain(src: std.lang.SourceLocation, props: Props, amount: f64) void {
    value.draw(src, .{ .value = .{ .number = amount }, .format = props.format, .treatment = .plain }, .{});
}

fn word(src: std.lang.SourceLocation, string: []const u8) void {
    text.draw(src, string, .{ .color = theme.tone(.muted), .dy = 1 }, .{});
}

test "what is left can be nothing, or less" {
    const full: Props = .{ .current = 1, .total = 1 };
    try std.testing.expectEqual(0, full.read().remaining);
    const over: Props = .{ .current = 12, .total = 10 };
    try std.testing.expectEqual(-2, over.read().remaining);
}

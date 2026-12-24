//! What is used of a budget, with a warning before it runs out.
const std = @import("std");
const totemui = @import("totemui");

const layout = totemui.kit.layout;

pub const Props = struct {
    used: f64,
    total: f64,
    /// The share of the total from which the meter warns.
    warning: f64 = 0.85,
};

pub fn draw(src: std.lang.SourceLocation, props: Props) void {
    const stack = layout.column(src, .{ .gap = 6 }, .{});
    defer stack.deinit();
    totemui.counter(@src(), .{ .current = props.used, .total = props.total, .om = .{ .remaining = .on } }, .{});
    if (props.total > 0) totemui.meter(@src(), .{
        .value = 100 * props.used / props.total,
        .om = .{ .threshold = 100 * props.warning },
    }, .{ .label = .{ .text = "Budget used" } });
}

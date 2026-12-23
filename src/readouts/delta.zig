//! How far a value has moved from a baseline.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const art = @import("../internal/art.zig");
const contract = @import("../internal/contract.zig");
const glyph = @import("../internal/glyph.zig");
const layout = @import("../internal/layout.zig");
const number = @import("../internal/number.zig");
const part = @import("../internal/part.zig");
const text = @import("../internal/text.zig");
const value = @import("value.zig");
const Frame = @import("../internal/frame.zig").Frame;

pub const Layout = enum { @"inline", stacked };

pub const Reading = struct {
    baseline: f64,
    current: f64,
    difference: f64,
    layout: Layout,
};

pub const Om = struct {
    /// The value it moved to, after an arrow.
    current: types.Part(Reading, struct {
        format: ?number.Format = null,
        treatment: value.Treatment = .plain,
        om: value.Om = .{},
    }) = .off,
};

pub const Props = struct {
    baseline: f64,
    current: f64,
    layout: Layout = .@"inline",
    format: ?number.Format = null,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{
        .baseline = props.baseline,
        .current = props.current,
        .difference = contract.check("delta", change(props.current, props.baseline)),
        .layout = props.layout,
    };
    var frame: Frame(Reading) = .init(src, "Delta", props.regions, reading, opts);
    defer frame.deinit();

    const stack = switch (props.layout) {
        .@"inline" => layout.row(@src(), .{ .gap = 4, .cross = .center }, .{}),
        .stacked => layout.column(@src(), .{ .gap = 2 }, .{}),
    };
    defer stack.deinit();
    {
        const comparison = layout.row(@src(), .{ .gap = 4, .cross = .center }, .{});
        defer comparison.deinit();
        value.draw(@src(), .{ .value = .{ .number = props.baseline }, .format = props.format, .treatment = .plain }, .{});
        if (props.om.current != .off) {
            glyph.draw(@src(), art.arrow, theme.tone(.muted), .{});
            if (part.resolve(props.om.current, reading)) |current| value.draw(@src(), .{
                .value = .{ .number = props.current },
                .format = current.format orelse props.format,
                .treatment = current.treatment,
                .om = current.om,
            }, .{});
        }
    }
    {
        const difference = layout.row(@src(), .{ .cross = .center }, .{});
        defer difference.deinit();
        const muted: text.Style = .{ .color = theme.tone(.muted), .dy = 1 };
        text.draw(@src(), "(", muted, .{});
        value.draw(@src(), .{
            .value = .{ .text = signed(reading.difference, number.text(props.format, reading.difference)) },
            .treatment = .accent,
        }, .{});
        text.draw(@src(), ")", muted, .{});
    }
}

/// Subtract, and round to the finer precision of the two inputs: 0.3 - 0.1 is 0.2.
fn change(current: f64, baseline: f64) error{NotFinite}!f64 {
    const difference = current - baseline;
    if (!std.math.isFinite(difference)) return error.NotFinite;
    const precision: usize = @intCast(@max(0, @max(number.places(current), number.places(baseline))));
    var buffer: [512]u8 = undefined;
    const digits = std.fmt.bufPrint(&buffer, "{d:.[1]}", .{ difference, @min(precision, 100) }) catch return difference;
    const rounded = std.fmt.parseFloat(f64, digits) catch return difference;
    return if (rounded == 0) 0 else rounded;
}

fn signed(difference: f64, string: []const u8) []const u8 {
    const arena = dvui.currentWindow().arena();
    const minus = std.mem.findAny(u8, string, "-") != null or std.mem.find(u8, string, "−") != null;
    if (difference > 0 and !std.mem.startsWith(u8, string, "+")) return arena.print("+{s}", .{string}) catch string;
    if (difference < 0 and !minus) return arena.print("-{s}", .{string}) catch string;
    return string;
}

test "a difference is as precise as its inputs" {
    try std.testing.expectEqual(0.2, try change(0.3, 0.1));
    try std.testing.expectEqual(20, try change(70, 50));
    try std.testing.expectEqual(-0.72, try change(0, 0.72));
    try std.testing.expectError(error.NotFinite, change(std.math.inf(f64), 0));
}

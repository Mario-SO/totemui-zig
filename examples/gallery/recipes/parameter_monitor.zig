//! A parameter now, against its baseline, over its history.
const std = @import("std");
const totemui = @import("totemui");

const layout = totemui.kit.layout;

pub const Props = struct {
    label: []const u8,
    baseline: f64,
    samples: []const f64,
    /// Seconds that the samples span.
    window: ?f64 = null,
};

pub fn draw(src: std.lang.SourceLocation, props: Props) void {
    const stack = layout.column(src, .{ .gap = 8 }, .{});
    defer stack.deinit();
    {
        const row = layout.row(@src(), .{ .gap = 4, .cross = .center }, .{});
        defer row.deinit();
        // The caption stays at the top of the line. Gravity only counts when it is not zero.
        totemui.label(@src(), .{ .text = props.label, .tone = .muted }, .{ .gravity_y = 0.001 });
        if (props.samples.len > 0) {
            const current = props.samples[props.samples.len - 1];
            totemui.value(@src(), .{ .value = .{ .number = current }, .om = .{ .unit = .{ .text = "%" } } }, .{});
            totemui.delta(@src(), .{ .baseline = props.baseline, .current = current }, .{ .margin = .{ .x = 12 } });
        }
    }
    totemui.sparkline(@src(), .{
        .samples = props.samples,
        .plot = .filled,
        .om = .{
            .latest = .off,
            .extrema = .on,
            .window = if (props.window) |seconds| .{ .value = seconds } else .off,
        },
    }, .{});
}

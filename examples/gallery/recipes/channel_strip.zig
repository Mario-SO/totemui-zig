//! A channel: its gain with the history behind it, its monitor switch and the level that comes out.
const std = @import("std");
const totemui = @import("totemui");
const Level = @import("../shared.zig").Shared.Level;

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

pub const Props = struct {
    /// The strip moves the gain and adds it to the history.
    level: *Level,
    monitor: *bool,
    /// The width that the strip may take. Its halves go below each other when they don't fit.
    room: f32,
    /// Tags for the two controls.
    gain_tag: ?[]const u8 = null,
    monitor_tag: ?[]const u8 = null,
};

/// Width of both halves and the gap between them.
pub const width = 430;
const gap = 32;

pub fn draw(src: std.lang.SourceLocation, props: Props) void {
    const strip = open(src, props.room);
    defer strip.deinit();
    {
        const half = layout.column(@src(), .{ .gap = 8 }, .{});
        defer half.deinit();
        drawGain(@src(), props, "Channel gain");
        drawHistory(@src(), props.level);
    }
    const half = layout.column(@src(), .{ .gap = 24 }, .{});
    defer half.deinit();
    drawMonitor(@src(), props, "MONITOR");
    drawOutput(@src(), props.level.output, "Channel output");
}

/// The two halves, side by side where both fit.
pub fn open(src: std.lang.SourceLocation, room: f32) *layout.Flex {
    return if (room < width)
        layout.column(src, .{ .gap = 24 }, .{})
    else
        layout.row(src, .{ .gap = gap }, .{});
}

pub fn drawGain(src: std.lang.SourceLocation, props: Props, name: []const u8) void {
    const result = totemui.fader(src, .{
        .label = "GAIN",
        .value = &props.level.gain,
        .om = .{
            .label = .on,
            .value = .{ .with = .{ .om = .{ .unit = .{ .text = "%" } } } },
            .scale = .on,
        },
    }, .{ .label = .{ .text = name }, .tag = props.gain_tag });
    if (result.changed) props.level.record();
}

pub fn drawHistory(src: std.lang.SourceLocation, level: *const Level) void {
    totemui.sparkline(src, .{ .samples = &level.samples, .om = .{ .latest = .off } }, .{});
}

pub fn drawMonitor(src: std.lang.SourceLocation, props: Props, name: []const u8) void {
    _ = totemui.toggle(src, .{
        .label = name,
        .checked = props.monitor,
        .om = .{ .label = .on, .state = .on },
    }, .{ .tag = props.monitor_tag });
}

pub fn drawOutput(src: std.lang.SourceLocation, output: f64, name: []const u8) void {
    const stack = layout.column(src, .{ .gap = 4 }, .{});
    defer stack.deinit();
    totemui.label(@src(), .{ .text = "OUTPUT", .tone = .muted }, .{});
    const row = layout.row(@src(), .{ .gap = 4 }, .{});
    defer row.deinit();
    totemui.meter(@src(), .{ .value = output, .om = .{ .scale = .off, .peak = 90 } }, .{ .label = .{ .text = name } });
    totemui.value(@src(), .{
        .value = .{ .number = output },
        .treatment = .plain,
        .om = .{ .unit = .{ .text = "%" } },
    }, .{ .margin = .{ .y = 6 } });
}

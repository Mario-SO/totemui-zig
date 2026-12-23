//! Elapsed time at one end, the visible span at the other.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const contract = @import("../internal/contract.zig");
const frames = @import("../internal/frame.zig");
const layout = @import("../internal/layout.zig");
const range = @import("../internal/range.zig");
const text = @import("../internal/text.zig");
const time = @import("time.zig");
const timeline = @import("../internal/timeline.zig");
const Painter = @import("../internal/pixels.zig").Painter;

pub const Ticks = enum { none, major };

/// Elapsed time and visible span are in seconds.
pub const Reading = struct { elapsed: f64, span: f64, ticks: Ticks };

pub const Om = struct {
    /// The time of day, in milliseconds since the Unix epoch.
    clock: union(enum) { off, at: i64, custom: types.Region(Reading) } = .off,
};

pub const Props = struct {
    elapsed: f64,
    span: f64,
    ticks: Ticks = .none,
    /// Width in whole pixels.
    length: f64 = 180,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const height = 28;
const baseline = 2;
const tick_height = 4;
const least_elapsed_width = 43;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const arena = dvui.currentWindow().arena();
    const reading: Reading = .{ .elapsed = props.elapsed, .span = props.span, .ticks = props.ticks };
    const travel = contract.check("time_axis", range.pixels(props.length, 100));
    const elapsed = contract.check("time_axis", timeline.durationText(arena, props.elapsed));
    const span = arena.print("{d}s", .{props.span}) catch "";
    var frame: frames.Frame(Reading) = .init(src, "TimeAxis", props.regions, reading, frames.outside(opts));
    defer frame.deinit();

    const width: f32 = @floatFromInt(travel);
    const defaults: dvui.Options = .{ .name = "Time axis", .role = .label, .min_size_content = .{ .w = width, .h = height } };
    const summary = arena.print("{s} of {s}", .{ elapsed, span }) catch elapsed;
    const axis = layout.row(@src(), .{}, defaults.override(frames.inside(opts, summary)));
    defer axis.deinit();

    const rs = axis.wd.contentRectScale();
    const tokens = theme.current();
    var painter: Painter = .init(rs);
    painter.rect(0, 7, @max(least_elapsed_width, text.body.width(elapsed) + 3), 13, tokens.paper);
    painter.rect(0, height - baseline, travel, baseline, tokens.muted);
    if (props.ticks == .major) for (0..5) |i| {
        painter.rect(tickPixel(i, travel), height - baseline - tick_height, 1, tick_height, tokens.muted);
    };
    painter.finish();
    text.paint(rs, elapsed, 2, 7, .{ .color = tokens.ink });
    text.paint(rs, span, width - text.body.width(span), 7, .{ .color = tokens.muted });

    if (props.om.clock == .off) return;
    const clock = layout.row(@src(), .{}, .{ .rect = .{ .x = 58, .y = 6 } });
    defer clock.deinit();
    switch (props.om.clock) {
        .off => unreachable,
        .at => |milliseconds| {
            // The clock is blue here, which `Time` has no setting for.
            var blue = tokens.*;
            blue.paper = tokens.blue;
            const outer = theme.set(blue);
            defer _ = theme.set(outer);
            time.draw(@src(), .{ .value = .{ .clock = milliseconds } }, .{});
        },
        .custom => |region| region.draw(reading),
    }
}

/// Ticks at every quarter, with one on the first and the last pixel.
fn tickPixel(index: usize, travel: i32) i32 {
    return @divFloor(@as(i32, @intCast(index)) * (travel - 1), 4);
}

test "ticks reach both ends" {
    try std.testing.expectEqual(0, tickPixel(0, 180));
    try std.testing.expectEqual(44, tickPixel(1, 180));
    try std.testing.expectEqual(179, tickPixel(4, 180));
}

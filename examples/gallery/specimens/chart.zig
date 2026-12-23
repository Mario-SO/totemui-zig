//! Chart: two channels over the last 48 seconds. Point at it to read them.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const chart = totemui.readouts.chart;

pub const State = struct {
    plot: chart.Plot = .line,
    om: chrome.Parts(struct {
        legend: bool = true,
        scale: bool = true,
        axis: bool = true,
        grid: bool = true,
        threshold: bool = false,
    }) = .{},
    cursor: ?usize = null,
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Plot", &state.plot);
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    totemui.chart(@src(), .{
        .label = "Throughput",
        .series = &load,
        .plot = state.plot,
        .width = 230,
        .height = 90,
        .range = .{ .start = -48, .end = 0 },
        .cursor = .{ .live = &state.cursor },
        .format = whole,
        .om = .{
            .legend = show.legend,
            .scale = if (show.scale) .{ .with = .{ .ticks = &.{ 0, 50, 100 } } } else .off,
            .axis = if (show.axis) .{ .with = .{ .ticks = &.{ -48, -24, 0 } } } else .off,
            .grid = show.grid,
            .threshold = if (show.threshold) 80 else null,
        },
    }, .{ .tag = "specimen-chart" });
}

fn whole(arena: std.mem.Allocator, value: f64) std.mem.Allocator.Error![]const u8 {
    return arena.print("{d:.0}", .{value});
}

const load = [_]chart.Series{
    .{ .id = "in", .label = "IN", .samples = &wave(.{ 46, 22, 5, 0, 9, 1.9 }) },
    .{ .id = "out", .label = "OUT", .samples = &wave(.{ 32, 14, 7, 2, 5, 2.6 }) },
};

/// A level, a slow wave (height, length, phase) and a fast one (height, rate).
fn wave(comptime shape: [6]f64) [48]f64 {
    @setEvalBranchQuota(10_000);
    const level, const slow, const length, const phase, const fast, const rate = shape;
    var samples: [48]f64 = undefined;
    for (&samples, 0..) |*sample, i| {
        const time: f64 = i;
        sample.* = level + slow * @sin(time / length + phase) + fast * @sin(time * rate);
    }
    return samples;
}

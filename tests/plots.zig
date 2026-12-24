//! Chart, Waveform, Spectrum and Heatmap: their sizes, and the cursor of a chart.
const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const nan = std.math.nan(f64);

const Scene = struct {
    var cursor: ?usize = null;
    var index: usize = 0;
    var above: usize = 0;

    const samples = [_]f64{ 1, 40, 3, nan };

    fn frame() !dvui.App.Result {
        const column = layout.column(@src(), .{}, .{});
        defer column.deinit();
        totemui.chart(@src(), .{
            .label = "Load",
            .series = &.{
                .{ .id = "x", .label = "X", .samples = &.{ 100, 50, 0 } },
                .{ .id = "y", .label = "Y", .samples = &.{ 0, nan } },
            },
            .width = 103,
            .height = 57,
            .cursor = .{ .live = &cursor },
            .om = .{ .scale = .on, .axis = .on, .threshold = 80 },
            .regions = .{ .below = .plain(read) },
        }, .{ .tag = "chart" });
        totemui.chart(@src(), .{
            .label = "Still",
            .series = &.{.{ .id = "x", .label = "X", .samples = &.{} }},
            .plot = .filled,
        }, .{ .tag = "still" });
        totemui.waveform(@src(), .{ .samples = &.{ 0, 1 }, .duration = 4, .position = 1 }, .{ .tag = "waveform" });
        totemui.spectrum(@src(), .{
            .samples = &samples,
            .range = .{ .start = 20, .end = 20_000 },
            .curve = .log,
            .cursor = 300,
            .om = .{ .axis = .on, .peaks = &samples, .waterfall = &.{ &samples, &samples } },
        }, .{ .tag = "spectrum" });
        totemui.heatmap(@src(), .{
            .label = "Hits",
            .rows = &.{.{ .id = "a", .label = "A", .values = &.{ 0, 1, 50, nan } }},
            .columns = &.{ "1", "2", "3", "4", "5" },
            .om = .{ .key = true },
        }, .{ .tag = "heatmap" });
        return .ok;
    }

    fn read(reading: totemui.readouts.chart.Reading) void {
        index = reading.index;
    }
};

fn expectSize(tag: []const u8, w: f32, h: f32) !void {
    try std.testing.expectEqual(dvui.Size{ .w = w, .h = h }, try support.sizeOf(tag));
}

test "plots have the size of their React originals" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try expectSize("chart", 103, 57);
    try expectSize("still", 320, 120);
    try expectSize("waveform", 240, 48);
    try expectSize("spectrum", 165, 53);
    // A label of 8, its gap of 8, and five cells of 12 under their names.
    try expectSize("heatmap", 76, 25);
}

test "the pointer and the arrows read the same samples" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.cursor = null;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(2, Scene.index);
    try support.moveTo("chart", 51, 20);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(1, Scene.cursor);
    try std.testing.expectEqual(1, Scene.index);

    // A pointer at rest leaves the cursor to the keys.
    try support.focus("chart", Scene.frame);
    try support.tap(.left, Scene.frame);
    try std.testing.expectEqual(0, Scene.cursor);
    try support.tap(.page_up, Scene.frame);
    try std.testing.expectEqual(2, Scene.cursor);
    try support.tap(.home, Scene.frame);
    try std.testing.expectEqual(0, Scene.cursor);
    try support.tap(.escape, Scene.frame);
    try std.testing.expectEqual(null, Scene.cursor);

    try support.moveTo("chart", 0, 20);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(0, Scene.cursor);
    try support.moveTo("chart", 500, 500);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(null, Scene.cursor);
}

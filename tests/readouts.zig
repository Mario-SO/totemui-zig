//! The sizes that the readouts take, which are the ones they have in the browser.
const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const layout = totemui.kit.layout;

const Scene = struct {
    const samples = [_]f64{ 10, 40, 20, 90 };

    fn frame() !dvui.App.Result {
        const column = layout.column(@src(), .{}, .{});
        defer column.deinit();
        totemui.label(@src(), .{ .text = "GAIN" }, .{ .tag = "label" });
        totemui.value(@src(), .{ .value = .{ .number = 70 } }, .{ .tag = "value" });
        totemui.binding(@src(), .{ .input = .key, .keys = &.{"K"} }, .{ .tag = "binding" });
        totemui.marker(@src(), .{ .shape = .square }, .{ .tag = "marker" });
        totemui.scale(@src(), .{}, .{ .tag = "scale" });
        totemui.meter(@src(), .{ .value = 40, .om = .{ .scale = .off } }, .{ .tag = "meter" });
        totemui.sparkline(@src(), .{ .samples = &samples, .om = .{ .latest = .off } }, .{ .tag = "sparkline" });
        {
            const slim = layout.column(@src(), .{}, .{ .min_size_content = .width(80), .max_size_content = .width(80) });
            defer slim.deinit();
            // Eleven characters of 7px fit. The second word starts a line, and breaks twice.
            totemui.kit.text.wrapped(@src(), "A BBBBBBBBBBBBBBBBBBBBBBBB", .{ .color = totemui.theme.tone(.paper) }, .{ .tag = "wrapped" });
        }
        return .ok;
    }
};

fn expectSize(tag: []const u8, w: f32, h: f32) !void {
    const size = try support.sizeOf(tag);
    std.testing.expectEqual(dvui.Size{ .w = w, .h = h }, size) catch |err| {
        std.debug.print("in {s}\n", .{tag});
        return err;
    };
}

test "readouts have the size of their React originals" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try expectSize("label", 32, 13);
    try expectSize("value", 20, 13);
    try expectSize("binding", 22, 22);
    try expectSize("marker", 4, 4);
    try std.testing.expectEqual(181, (try support.sizeOf("scale")).w);
    try std.testing.expectEqual(181, (try support.sizeOf("meter")).w);
    try std.testing.expectEqual(165, (try support.sizeOf("sparkline")).w);
}

test "wrapped text breaks a word longer than its line" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try expectSize("wrapped", 80, 4 * 13);
}

const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Scene = struct {
    var source: []const u8 = "a";
    var committed: ?totemui.Commit([]const u8) = null;
    var reversed = false;
    var arrangement: totemui.signals.selector.Arrangement = .row;

    const options = [_]totemui.signals.selector.Option{
        .{ .id = "a", .label = "A" },
        .{ .id = "b", .label = "B", .disabled = true },
        .{ .id = "c", .label = "C" },
    };

    fn frame() !dvui.App.Result {
        const result = totemui.selector(@src(), .{
            .label = "SOURCE",
            .value = &source,
            .options = if (reversed) &.{ options[2], options[1], options[0] } else &options,
            .arrangement = arrangement,
        }, .{ .tag = "source" });
        if (result.commit) |commit| committed = commit;
        return .ok;
    }
};

test "a click picks an option, and arrows skip the disabled one" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    // Each option is 22px wide with 4px between them.
    try support.moveTo("source", 58, 10);
    try dvui.testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("c", Scene.source);
    try std.testing.expectEqual(.pointer, Scene.committed.?.source);

    try support.tap(.left, Scene.frame);
    try std.testing.expectEqualStrings("a", Scene.source);
    // Focus moved along, so the next arrow starts from there and wraps.
    try support.tap(.left, Scene.frame);
    try std.testing.expectEqualStrings("c", Scene.source);

    try support.moveTo("source", 32, 10);
    try dvui.testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("c", Scene.source);
}

test "the focus follows its option to another line" {
    var stage = try support.open();
    defer stage.deinit();
    defer Scene.reversed = false;
    defer Scene.arrangement = .row;
    Scene.source = "a";
    Scene.arrangement = .{ .columns = 2 };
    try support.settle(Scene.frame);
    try support.tap(.tab, Scene.frame);
    const focused = dvui.focusedWidgetId().?;
    Scene.reversed = true;
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(focused, dvui.focusedWidgetId().?);
    // From the last option around to the first one, which is now C.
    try support.tap(.right, Scene.frame);
    try std.testing.expectEqualStrings("c", Scene.source);
    try support.tap(.end, Scene.frame);
    try std.testing.expectEqualStrings("a", Scene.source);
}

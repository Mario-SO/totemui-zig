const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

const Scene = struct {
    var props: totemui.readouts.alert.Props = undefined;
    var dismissals: usize = 0;
    var retries: usize = 0;
    var room: f32 = 600;

    fn frame() !dvui.App.Result {
        const column = layout.column(@src(), .{}, .{ .min_size_content = .width(room), .max_size_content = .width(room) });
        defer column.deinit();
        const result = totemui.alert(@src(), props, .{ .tag = "alert", .expand = .horizontal });
        dismissals += @intFromBool(result.dismissed != null);
        return .ok;
    }

    fn drawRetry(_: totemui.readouts.alert.Reading) void {
        const result = totemui.button(@src(), .{ .action = "RETRY" }, .{ .tag = "retry" });
        retries += @intFromBool(result.clicked != null);
    }
};

test "an alert grows with its message and leaves room for its controls" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.room = 600;
    Scene.props = .{ .title = "LINK UP", .level = .good };
    try support.settle(Scene.frame);
    try std.testing.expectEqual(1 + 5 + 13 + 3 + 1, (try support.sizeOf("alert")).h);

    Scene.props.content = .{ .text = "Both channels locked." };
    try support.settle(Scene.frame);
    try std.testing.expectEqual(1 + 5 + 13 + 2 + 13 + 3 + 1, (try support.sizeOf("alert")).h);

    // 21 characters no longer fit next to the level.
    Scene.room = 180;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(1 + 5 + 13 + 2 + 2 * 13 + 3 + 1, (try support.sizeOf("alert")).h);
}

test "an alert reports its action and its dismissal" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.room = 600;
    Scene.dismissals = 0;
    Scene.retries = 0;
    Scene.props = .{ .title = "CRC MISMATCH", .level = .@"error", .action = .plain(Scene.drawRetry), .dismissible = true };
    try support.settle(Scene.frame);
    try support.click("retry", Scene.frame);
    try std.testing.expectEqual(1, Scene.retries);
    try std.testing.expectEqual(0, Scene.dismissals);
    try support.click("alert dismiss", Scene.frame);
    try std.testing.expectEqual(1, Scene.dismissals);
}

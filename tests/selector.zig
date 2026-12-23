const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Scene = struct {
    var source: []const u8 = "a";
    var committed: ?totemui.Commit([]const u8) = null;
    var group: ?dvui.Id = null;

    const options = [_]totemui.signals.selector.Option{
        .{ .id = "a", .label = "A" },
        .{ .id = "b", .label = "B", .disabled = true },
        .{ .id = "c", .label = "C" },
    };

    fn frame() !dvui.App.Result {
        const result = totemui.selector(@src(), .{ .label = "SOURCE", .value = &source, .options = &options }, .{ .tag = "source" });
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

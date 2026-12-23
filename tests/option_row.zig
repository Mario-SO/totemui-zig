const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Scene = struct {
    var selected = false;

    fn frame() !dvui.App.Result {
        const result = totemui.optionRow(@src(), .{ .name = "KICK", .selected = &selected }, .{ .tag = "kick" });
        if (result.changed) try std.testing.expectEqual(selected, result.commit.?.value);
        return .ok;
    }
};

test "a click selects the row and another clears it" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try support.click("kick", Scene.frame);
    try std.testing.expect(Scene.selected);
    try support.tap(.enter, Scene.frame);
    try std.testing.expect(!Scene.selected);
}

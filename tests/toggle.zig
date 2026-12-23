const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Scene = struct {
    var on = false;
    var commits: usize = 0;

    fn frame() !dvui.App.Result {
        const result = totemui.toggle(@src(), .{ .label = "MUTE", .checked = &on }, .{ .tag = "mute" });
        if (result.commit) |commit| {
            commits += 1;
            try std.testing.expectEqual(on, commit.value);
        }
        try std.testing.expectEqual(on, result.reading.checked);
        return .ok;
    }
};

test "a click and a key flip the switch, and each commits" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try support.click("mute", Scene.frame);
    try std.testing.expect(Scene.on);
    try support.tap(.space, Scene.frame);
    try std.testing.expect(!Scene.on);
    try std.testing.expectEqual(2, Scene.commits);
}

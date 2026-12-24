const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const testing = dvui.testing;
const Command = totemui.signals.transport.Command;

const Scene = struct {
    var playback: totemui.signals.transport.Playback = .paused;
    var command: ?Command = null;
    var disabled = false;
    var maximal = false;

    fn frame() !dvui.App.Result {
        const block = totemui.kit.layout.column(@src(), .{}, .{ .tag = "block" });
        defer block.deinit();
        const result = totemui.transport(@src(), .{
            .label = "Player",
            .playback = playback,
            .position = 24,
            .duration = 60,
            .disabled = disabled,
            .om = if (maximal) .{
                .status = .on,
                .clock = .on,
                .speed = .{ .rate = 1 },
                .progress = .on,
                .binding = .{ .with = .{ .input = .key, .keys = &.{"SPACE"} } },
            } else .{},
        }, .{ .tag = "player" });
        if (result.command) |asked| command = asked;
        return .ok;
    }

    fn click(x: f32) !?Command {
        command = null;
        try support.moveTo("player", x, 13);
        try testing.click(.left);
        _ = try support.step(frame);
        return command;
    }
};

// Buttons of 54, 27, 27 and 54px, 4px apart.
const back = 27;
const play = 58 + 13;
const stop = 89 + 13;
const forward = 120 + 27;

test "each button asks for its command" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.disabled = false;
    Scene.maximal = false;
    Scene.playback = .paused;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(dvui.Size{ .w = 174, .h = 27 }, try support.sizeOf("player"));
    try std.testing.expectEqual(.back, (try Scene.click(back)).?);
    try std.testing.expectEqual(.play, (try Scene.click(play)).?);
    try std.testing.expectEqual(.stop, (try Scene.click(stop)).?);
    try std.testing.expectEqual(.forward, (try Scene.click(forward)).?);
    Scene.playback = .playing;
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(.pause, (try Scene.click(play)).?);

    // The clicked button has the keyboard.
    Scene.command = null;
    try support.tap(.space, Scene.frame);
    try std.testing.expectEqual(.pause, Scene.command.?);
}

test "a disabled transport is quiet, and its parts have their places" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.disabled = true;
    Scene.maximal = false;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(null, try Scene.click(play));
    try std.testing.expectEqual(null, try Scene.click(stop));
    Scene.maximal = true;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(dvui.Size{ .w = 174, .h = 135 }, try support.sizeOf("block"));
}

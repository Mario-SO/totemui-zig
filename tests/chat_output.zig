const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

const Scene = struct {
    var props: totemui.readouts.chat_output.Props = undefined;
    var room: f32 = 1000;

    fn frame() !dvui.App.Result {
        const column = layout.column(@src(), .{}, .{ .min_size_content = .width(room), .max_size_content = .width(room) });
        defer column.deinit();
        totemui.chatOutput(@src(), props, .{ .tag = "chat", .expand = .horizontal });
        return .ok;
    }
};

test "an answer keeps its measure, and shrinks in a narrower parent" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.room = 1000;
    Scene.props = .{ .runs = &.{ .{ .text = "First.\n\nSecond " }, .{ .text = "line", .highlight = .blue } } };
    try support.settle(Scene.frame);
    // Two lines and a blank one, inside 16px of padding.
    try std.testing.expectEqual(16 + 34 + 16 + 34 + 16, (try support.sizeOf("chat")).h);

    Scene.props.size = .compact;
    Scene.props.om = .{ .header = .{ .text = "TOTEMUI" }, .time = .{ .value = 12 }, .streaming = .on };
    try support.settle(Scene.frame);
    try std.testing.expectEqual(12 + 15 + 8 + 18 + 8 + 18 + 8 + 15 + 12, (try support.sizeOf("chat")).h);

    // Seven characters of 7px fit: "Second" and "line" part.
    Scene.props.om = .{};
    Scene.room = 24 + 49;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(12 + 18 + 8 + 18 + 18 + 12, (try support.sizeOf("chat")).h);
}

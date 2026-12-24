const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const testing = dvui.testing;

const Scene = struct {
    var view: []const u8 = "a";
    var changes: usize = 0;
    var disabled = false;
    var panel = true;
    var reversed = false;
    /// The room for the tabs. Null gives them all they need.
    var room: ?f32 = null;

    const items = [_]totemui.signals.tabs.Tab{
        .{ .id = "a", .label = "A" },
        .{ .id = "b", .label = "B", .disabled = true },
        .{ .id = "c", .label = "C", .count = 2 },
        .{ .id = "d", .label = "DELTA" },
    };

    fn reset() void {
        view = "a";
        changes = 0;
        disabled = false;
        panel = true;
        reversed = false;
        room = null;
    }

    fn frame() !dvui.App.Result {
        const block = totemui.kit.layout.column(@src(), .{}, .{
            .tag = "block",
            .rect = if (room) |across| .{ .x = 20, .y = 20, .w = across, .h = 100 } else null,
        });
        defer block.deinit();
        const tabs = totemui.tabs(@src(), .{
            .label = "Views",
            .tabs = if (reversed) &.{ items[3], items[2], items[1], items[0] } else &items,
            .value = &view,
            .disabled = disabled,
            .panel = panel,
        }, .{ .tag = "views", .expand = if (room != null) .horizontal else null });
        defer tabs.deinit();
        if (tabs.changed) changes += 1;
        if (panel) _ = totemui.button(@src(), .{ .action = tabs.reading.value }, .{ .tag = "content" });
        return .ok;
    }

    fn click(x: f32) !void {
        try support.moveTo("views", x, 10);
        try testing.click(.left);
        _ = try support.step(frame);
    }
};

// Tabs of 26, 26, 40 and 58px, 2px apart.
const width = 26 + 26 + 40 + 58 + 6;

test "arrows skip a disabled tab and wrap" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try std.testing.expectEqual(dvui.Size{ .w = width, .h = 21 }, try support.sizeOf("views"));
    try std.testing.expectEqual(dvui.Size{ .w = width, .h = 21 + 8 + 27 }, try support.sizeOf("block"));
    try support.tap(.tab, Scene.frame);
    try support.tap(.right, Scene.frame);
    try std.testing.expectEqualStrings("c", Scene.view);
    // Focus moved along.
    for (0..2) |_| try support.tap(.right, Scene.frame);
    try std.testing.expectEqualStrings("a", Scene.view);
    try support.tap(.left, Scene.frame);
    try std.testing.expectEqualStrings("d", Scene.view);
    try support.tap(.home, Scene.frame);
    try std.testing.expectEqualStrings("a", Scene.view);
    try support.tap(.end, Scene.frame);
    try std.testing.expectEqualStrings("d", Scene.view);
    try std.testing.expectEqual(6, Scene.changes);
}

test "Tab goes from the tabs to the panel, and into it" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    for (0..2) |_| try support.tap(.tab, Scene.frame);
    try std.testing.expect(dvui.focusedWidgetId() != null);
    try std.testing.expect(dvui.focusedWidgetId() != (try testing.tagGet("content")).id);
    try support.tap(.tab, Scene.frame);
    try testing.expectFocused("content");
}

test "a click selects, unless the tab is disabled" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    Scene.panel = false;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(21, (try support.sizeOf("block")).h);
    try Scene.click(28 + 13);
    try std.testing.expectEqualStrings("a", Scene.view);
    try Scene.click(56 + 13);
    try std.testing.expectEqualStrings("c", Scene.view);
    Scene.disabled = true;
    _ = try support.step(Scene.frame);
    try Scene.click(13);
    try std.testing.expectEqualStrings("c", Scene.view);
}

test "tabs without room scroll to the one that has the keyboard" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    Scene.room = 60;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(60, (try support.sizeOf("views")).w);
    try support.tap(.tab, Scene.frame);
    try support.tap(.end, Scene.frame);
    _ = try support.step(Scene.frame);
    try support.tap(.home, Scene.frame);
    try support.tap(.end, Scene.frame);
    _ = try support.step(Scene.frame);
    // DELTA now fills the end of the row, so a click there keeps it.
    try Scene.click(8);
    try std.testing.expectEqualStrings("d", Scene.view);
}

test "the focus follows its tab when the tabs change order" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try support.tap(.tab, Scene.frame);
    Scene.reversed = true;
    _ = try support.step(Scene.frame);
    // From A, which is now the last one, to C past the disabled B.
    try support.tap(.left, Scene.frame);
    try std.testing.expectEqualStrings("c", Scene.view);
}

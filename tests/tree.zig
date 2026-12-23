const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const testing = dvui.testing;
const Node = totemui.signals.tree.Node;

const Scene = struct {
    var file: ?[]const u8 = null;
    var changes: usize = 0;
    var toggles: usize = 0;
    var disabled = false;
    /// Null leaves the open branches to the tree.
    var bound: ?[]const []const u8 = null;
    var expanded: usize = 0;

    const nodes = [_]Node{
        .{ .id = "src", .label = "SRC", .children = &.{
            .{ .id = "lib", .label = "LIB", .children = &.{.{ .id = "core", .label = "CORE" }} },
            .{ .id = "app", .label = "APP" },
        } },
        .{ .id = "docs", .label = "DOCS", .children = &.{} },
        .{ .id = "readme", .label = "README" },
    };

    fn reset() void {
        file = null;
        changes = 0;
        toggles = 0;
        disabled = false;
        bound = null;
    }

    fn frame() !dvui.App.Result {
        const result = totemui.tree(@src(), .{
            .label = "Files",
            .nodes = &nodes,
            .selected = &file,
            .expanded = if (bound) |ids| .{ .now = ids } else .{ .initially = &.{} },
            .disabled = disabled,
        }, .{ .tag = "files" });
        if (result.changed) changes += 1;
        if (result.toggled != null) toggles += 1;
        expanded = result.reading.expanded.len;
        return .ok;
    }

    fn rows() !f32 {
        _ = try support.step(frame);
        _ = try support.step(frame);
        return (try support.sizeOf("files")).h / 17;
    }

    fn click(row: f32) !void {
        try support.moveTo("files", 100, 17 * row + 8);
        try testing.click(.left);
        _ = try support.step(frame);
    }
};

test "the keyboard walks in and out, and finds rows by letter" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try std.testing.expectEqual(3, try Scene.rows());
    try support.tap(.tab, Scene.frame);
    try support.tap(.right, Scene.frame);
    try std.testing.expectEqual(5, try Scene.rows());
    // Into SRC, open LIB, into LIB.
    for (0..3) |_| try support.tap(.right, Scene.frame);
    try std.testing.expectEqual(6, try Scene.rows());
    try support.tap(.space, Scene.frame);
    try std.testing.expectEqualStrings("core", Scene.file.?);
    // Back out to LIB, which then closes.
    for (0..2) |_| try support.tap(.left, Scene.frame);
    try std.testing.expectEqual(5, try Scene.rows());
    try testing.writeText("r");
    _ = try support.step(Scene.frame);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("readme", Scene.file.?);
    // An empty branch opens too, with nothing in it.
    try support.tap(.up, Scene.frame);
    try support.tap(.right, Scene.frame);
    try std.testing.expectEqual(5, try Scene.rows());
    try std.testing.expectEqual(2, Scene.expanded);
    try support.tap(.home, Scene.frame);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("src", Scene.file.?);
    try std.testing.expectEqual(3, try Scene.rows());
}

test "a click selects a row and opens a branch" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try Scene.click(0);
    try std.testing.expectEqualStrings("src", Scene.file.?);
    try std.testing.expectEqual(5, try Scene.rows());
    try Scene.click(2);
    try std.testing.expectEqualStrings("app", Scene.file.?);
    try std.testing.expectEqual(2, Scene.changes);
    try Scene.click(2);
    try std.testing.expectEqual(2, Scene.changes);
    // Tab returns to the row that had the keyboard.
    dvui.focusWidget(null, null, null);
    _ = try support.step(Scene.frame);
    try support.tap(.tab, Scene.frame);
    try support.tap(.up, Scene.frame);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("lib", Scene.file.?);
}

test "the app can keep the open branches itself" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    Scene.bound = &.{};
    try support.settle(Scene.frame);
    try Scene.click(0);
    try std.testing.expectEqual(1, Scene.toggles);
    try std.testing.expectEqual(3, try Scene.rows());
    Scene.bound = &.{ "src", "lib" };
    try std.testing.expectEqual(6, try Scene.rows());
}

test "a disabled tree is still" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    Scene.disabled = true;
    try support.settle(Scene.frame);
    try Scene.click(0);
    try std.testing.expectEqual(null, Scene.file);
    try std.testing.expectEqual(3, try Scene.rows());
}

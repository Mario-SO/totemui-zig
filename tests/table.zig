const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const Table = totemui.readouts.table;

const Scene = struct {
    var selected: []const u8 = "";
    var selection: Table.Selected = .none;
    var om: Table.Om = .{};
    var result: Table.Result = undefined;
    var commits: usize = 0;

    fn frame() !dvui.App.Result {
        result = totemui.table(@src(), .{
            .label = "Targets",
            .columns = &.{ .{ .id = "id", .label = "TRK" }, .{ .id = "x", .label = "X", .@"align" = .end } },
            .rows = &.{
                .{ .id = "01", .cells = &.{ .{ .text = "01" }, .{ .number = -30 } } },
                .{ .id = "02", .cells = &.{ .{ .text = "02" }, .{ .number = 19 } }, .tone = .red },
                .{ .id = "03", .cells = &.{ .{ .text = "03" }, .{ .custom = .plain(level) } } },
            },
            .selected = selection,
            .om = om,
        }, .{ .tag = "targets" });
        commits += @intFromBool(result.commit != null);
        return .ok;
    }

    fn level(_: Table.Row) void {
        totemui.meter(@src(), .{ .value = 40, .length = 50, .om = .{ .scale = .off, .peak = 60 } }, .{});
    }

    fn start() !dvui.testing {
        selected = "";
        selection = .{ .choice = &selected };
        om = .{};
        commits = 0;
        const stage = try support.open();
        try support.settle(frame);
        return stage;
    }
};

test "a table fits its cells" {
    var stage = try Scene.start();
    defer stage.deinit();
    // 24px and 50px of content, a header of 17, two rows of 16 and one around a meter of 18.
    try std.testing.expectEqual(dvui.Size{ .w = 4 + 24 + 10 + 4 + 50 + 4, .h = 17 + 16 + 16 + 19 }, try support.sizeOf("targets"));
    Scene.om = .{ .header = false, .rules = true };
    try support.settle(Scene.frame);
    try std.testing.expectEqual(16 + 1 + 16 + 1 + 19, (try support.sizeOf("targets")).h);
}

test "the pointer and the keyboard pick a row" {
    var stage = try Scene.start();
    defer stage.deinit();
    try support.click("targets 02", Scene.frame);
    try std.testing.expectEqualStrings("02", Scene.selected);
    try std.testing.expectEqualStrings("02", Scene.result.reading.selected.?);
    try std.testing.expectEqual(totemui.Source.pointer, Scene.result.commit.?.source);
    // The same row again changes nothing.
    try support.click("targets 02", Scene.frame);
    try std.testing.expectEqual(1, Scene.commits);

    try dvui.testing.pressKey(.tab, .none);
    _ = try support.step(Scene.frame);
    try dvui.testing.expectFocused("targets 03");
    try support.tap(.space, Scene.frame);
    try std.testing.expectEqualStrings("03", Scene.selected);
    try std.testing.expectEqual(2, Scene.commits);
}

test "a table without a choice cannot be changed" {
    var stage = try Scene.start();
    defer stage.deinit();
    Scene.selection = .{ .shown = "01" };
    try support.settle(Scene.frame);
    try support.moveTo("targets", 10, 40);
    try dvui.testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("01", Scene.result.reading.selected.?);
    try std.testing.expect(!Scene.result.changed);
}

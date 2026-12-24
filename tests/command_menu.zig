const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const testing = dvui.testing;

const Scene = struct {
    var ran: []const u8 = "";
    var disabled = false;
    var active: []const u8 = "";
    // The reading lives for one frame, so this keeps what the tests look at.
    var matched: [4][]const u8 = undefined;
    var count: usize = 0;
    var typed: usize = 0;

    const commands = [_]totemui.signals.command_menu.Command{
        .{ .id = "open", .label = "REOPEN", .group = "FILE" },
        .{ .id = "run", .label = "RUN", .group = "TOOLS", .keywords = "check" },
        .{ .id = "off", .label = "OPEN", .group = "FILE", .disabled = true },
        .{ .id = "pen", .label = "O PEN", .group = "TOOLS" },
    };

    fn frame() !dvui.App.Result {
        const result = totemui.commandMenu(@src(), .{
            .label = "Run",
            .commands = &commands,
            .rows = 3,
            .disabled = disabled,
            .auto_focus = true,
        }, .{ .tag = "menu" });
        if (result.selected) |id| ran = id;
        active = if (result.reading.active) |command| command.id else "";
        count = result.reading.matches.len;
        for (result.reading.matches, matched[0..count]) |command, *id| id.* = command.id;
        typed = result.reading.query.len;
        return .ok;
    }

    fn write(text: []const u8) !void {
        try testing.writeText(text);
        _ = try support.step(frame);
    }

    /// Point at a position in the menu. The text starts 23px to the right of its corner, 8px down.
    fn moveTo(x: f32, y: f32) !void {
        try support.moveTo("menu", x - 23, y - 8);
    }
};

test "arrows wrap over what can run, and Enter runs it" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.ran = "";
    Scene.disabled = false;
    try support.settle(Scene.frame);
    // It takes the keyboard itself.
    try testing.expectFocused("menu");
    try std.testing.expectEqualStrings("open", Scene.active);
    try support.tap(.down, Scene.frame);
    try std.testing.expectEqualStrings("run", Scene.active);
    try support.tap(.down, Scene.frame);
    try support.tap(.down, Scene.frame);
    try std.testing.expectEqualStrings("open", Scene.active);
    try support.tap(.up, Scene.frame);
    try std.testing.expectEqualStrings("pen", Scene.active);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("pen", Scene.ran);
    try std.testing.expectEqualStrings("open", Scene.active);
}

test "a search ranks, and running a command clears it" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.ran = "";
    Scene.disabled = false;
    try support.settle(Scene.frame);
    try Scene.write("open");
    try std.testing.expectEqual(3, Scene.count);
    // The whole word is first, though it cannot run.
    for ([_][]const u8{ "off", "open", "pen" }, Scene.matched[0..3]) |id, match| try std.testing.expectEqualStrings(id, match);
    try std.testing.expectEqualStrings("open", Scene.active);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("open", Scene.ran);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(0, Scene.typed);
    try std.testing.expectEqual(4, Scene.count);

    try Scene.write("check");
    try std.testing.expectEqualStrings("run", Scene.active);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("run", Scene.ran);

    try Scene.write("zz");
    try std.testing.expectEqual(0, Scene.count);
    try std.testing.expectEqualStrings("", Scene.active);
    Scene.ran = "";
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("", Scene.ran);
}

test "the pointer picks without taking the keyboard" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.ran = "";
    Scene.disabled = false;
    try support.settle(Scene.frame);
    // A border, 28px of field and 21px of group name come first. OPEN is the second row of FILE.
    try Scene.moveTo(40, 50 + 22 + 10);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("", Scene.ran);
    try testing.expectFocused("menu");
    try Scene.moveTo(40, 50 + 10);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("open", Scene.active);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("open", Scene.ran);
    try testing.expectFocused("menu");
}

test "the list scrolls to the current row" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.ran = "";
    Scene.disabled = false;
    try support.settle(Scene.frame);
    try support.tap(.up, Scene.frame);
    _ = try support.step(Scene.frame);
    // The last row now ends at the bottom of the three that show.
    try Scene.moveTo(40, 29 + 66 - 11);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("pen", Scene.ran);
}

test "a disabled menu does nothing" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.ran = "";
    Scene.disabled = true;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(null, dvui.focusedWidgetId());
    try Scene.moveTo(40, 50 + 10);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("", Scene.ran);
}

test "text, an arrow and Enter in one frame run the second match" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.ran = "";
    Scene.disabled = false;
    try support.settle(Scene.frame);
    try testing.writeText("pen");
    try testing.pressKey(.down, .none);
    try testing.pressKey(.enter, .none);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("open", Scene.ran);

    // An arrow after the text counts without Enter too.
    _ = try support.step(Scene.frame);
    try testing.writeText("pen");
    try testing.pressKey(.down, .none);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("open", Scene.active);
}

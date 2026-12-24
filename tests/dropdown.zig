const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const testing = dvui.testing;

const Scene = struct {
    var rate: []const u8 = "b";
    var committed: ?totemui.Source = null;
    var commits: usize = 0;
    var disabled = false;
    var labelled = false;
    var flat = false;
    var top: f32 = 10;
    var hits: usize = 0;
    var shown: []const totemui.signals.dropdown.Option = &options;

    const options = [_]totemui.signals.dropdown.Option{
        .{ .id = "a", .label = "ALPHA" },
        .{ .id = "b", .label = "BETA" },
        .{ .id = "c", .label = "BASS", .disabled = true },
        .{ .id = "d", .label = "DELTA" },
    };

    fn reset() void {
        rate = "b";
        committed = null;
        commits = 0;
        disabled = false;
        labelled = false;
        flat = false;
        top = 10;
        hits = 0;
        shown = &options;
    }

    fn frame() !dvui.App.Result {
        const result = totemui.dropdown(@src(), .{
            .label = "RATE",
            .value = &rate,
            .options = shown,
            .disabled = disabled,
            .flat = flat,
            .om = .{ .label = if (labelled) .on else .off },
        }, .{ .tag = "rate", .rect = .{ .x = 10, .y = top, .w = 200, .h = 60 } });
        if (result.commit) |commit| {
            committed = commit.source;
            commits += 1;
        }
        const button = totemui.button(@src(), .{ .action = "OTHER" }, .{ .tag = "other", .rect = .{ .x = 300, .y = 10, .w = 90, .h = 27 } });
        if (button.clicked != null) hits += 1;
        return .ok;
    }

    /// Point at an option of the list, which starts 2px under the 27px control, with a 2px rim.
    fn moveTo(index: f32) !void {
        try support.moveTo("rate", 30, 27 + 2 + 2 + 22 * index + 10);
    }
};

test "a flat one is a line of text, and opens the same list" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    Scene.flat = true;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(dvui.Size{ .w = 4 * 8 + 14, .h = 13 }, try support.sizeOf("rate"));
    try support.click("rate", Scene.frame);
    try support.moveTo("rate", 30, 13 + 2 + 2 + 10);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("a", Scene.rate);
}

test "a click opens the list, and another picks" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    // As wide as the selected label, with room for the arrow.
    try std.testing.expectEqual(dvui.Size{ .w = 4 * 8 + 37, .h = 27 }, try support.sizeOf("rate"));
    try support.click("rate", Scene.frame);
    try Scene.moveTo(2);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("b", Scene.rate);
    try Scene.moveTo(3);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("d", Scene.rate);
    try std.testing.expectEqual(.pointer, Scene.committed.?);
    try testing.expectFocused("rate");
    // The list is gone.
    try Scene.moveTo(0);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("d", Scene.rate);
}

test "a press can slide to an option" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try testing.moveTo("rate");
    try support.press();
    _ = try support.step(Scene.frame);
    try Scene.moveTo(0);
    _ = try support.step(Scene.frame);
    try support.release();
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("a", Scene.rate);
}

test "the keyboard opens, moves, picks and closes" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try support.focus("rate", Scene.frame);
    try support.tap(.down, Scene.frame);
    try std.testing.expectEqualStrings("b", Scene.rate);
    // Past the disabled option.
    try support.tap(.down, Scene.frame);
    try support.tap(.down, Scene.frame);
    try std.testing.expectEqualStrings("b", Scene.rate);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("d", Scene.rate);
    try std.testing.expectEqual(.keyboard, Scene.committed.?);

    try support.tap(.space, Scene.frame);
    try support.tap(.home, Scene.frame);
    try support.tap(.escape, Scene.frame);
    try std.testing.expectEqualStrings("d", Scene.rate);
    try support.tap(.space, Scene.frame);
    try support.tap(.home, Scene.frame);
    try support.tap(.space, Scene.frame);
    try std.testing.expectEqualStrings("a", Scene.rate);
    // Picking the same option again is not an edit.
    try support.tap(.enter, Scene.frame);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqual(2, Scene.commits);
}

test "typing picks by name" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try support.focus("rate", Scene.frame);
    try testing.writeText("de");
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("d", Scene.rate);
}

test "a click elsewhere closes the list and does its own work" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try support.click("rate", Scene.frame);
    try support.click("other", Scene.frame);
    try std.testing.expectEqual(1, Scene.hits);
    try Scene.moveTo(3);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("b", Scene.rate);
}

test "near the bottom of the window the list opens upwards" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    Scene.top = 860;
    try support.settle(Scene.frame);
    try support.click("rate", Scene.frame);
    // Four rows and two rims end 2px above the control.
    try support.moveTo("rate", 30, -2 - 92 + 2 + 10);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("a", Scene.rate);
}

test "the label reaches the control, unless it is disabled" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    Scene.labelled = true;
    try support.settle(Scene.frame);
    try support.moveTo("rate", 4, -12);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try testing.expectFocused("rate");
    Scene.disabled = true;
    _ = try support.step(Scene.frame);
    try support.click("rate", Scene.frame);
    try Scene.moveTo(0);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqualStrings("b", Scene.rate);
}

/// Open the list with the keyboard and walk to the last option.
fn walkToTheEnd() !void {
    try support.settle(Scene.frame);
    try support.focus("rate", Scene.frame);
    try support.tap(.space, Scene.frame);
    try support.tap(.end, Scene.frame);
}

test "the highlight follows its option when the list changes order" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try walkToTheEnd();
    Scene.shown = &.{ Scene.options[3], Scene.options[0], Scene.options[1] };
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("d", Scene.rate);
}

test "an option that leaves the open list cannot be picked" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try walkToTheEnd();
    Scene.shown = Scene.options[0..3];
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("b", Scene.rate);
    try std.testing.expectEqual(0, Scene.commits);

    // The arrows go on from the selected option.
    Scene.shown = &Scene.options;
    try walkToTheEnd();
    Scene.shown = Scene.options[0..2];
    try support.tap(.up, Scene.frame);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("a", Scene.rate);
}

test "an open list can become empty" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try walkToTheEnd();
    Scene.shown = &.{};
    for ([_]dvui.enums.Key{ .down, .up, .page_down, .end, .enter }) |code| try support.tap(code, Scene.frame);
    try std.testing.expectEqualStrings("b", Scene.rate);
    try std.testing.expectEqual(0, Scene.commits);
}

test "an option that gets disabled under the highlight cannot be picked" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try walkToTheEnd();
    var changed = Scene.options;
    changed[3].disabled = true;
    Scene.shown = &changed;
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("b", Scene.rate);
    try std.testing.expectEqual(0, Scene.commits);
}

const Long = struct {
    const Option = totemui.signals.dropdown.Option;
    var options: [40]Option = undefined;
    var rate: []const u8 = "";

    fn frame() !dvui.App.Result {
        _ = totemui.dropdown(@src(), .{ .label = "RATE", .value = &rate, .options = &options }, .{ .tag = "rate" });
        return .ok;
    }
};

test "the list scrolls to a highlight that moved with its option" {
    var stage = try support.openAt(.{ .w = 400, .h = 200 });
    defer stage.deinit();
    const ids = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMN";
    for (&Long.options, 0..) |*option, i| option.* = .{ .id = ids[i..][0..1], .label = "OPTION" };
    Long.rate = "a";
    try support.settle(Long.frame);
    try support.focus("rate", Long.frame);
    try support.tap(.space, Long.frame);
    try support.tap(.end, Long.frame);
    std.mem.reverse(Long.Option, &Long.options);
    for (0..2) |_| _ = try support.step(Long.frame);
    // The highlight is the first row now. A click on the first row in view must be that one.
    try support.moveTo("rate", 30, 27 + 2 + 2 + 10);
    try testing.click(.left);
    _ = try support.step(Long.frame);
    try std.testing.expectEqualStrings("N", Long.rate);
}

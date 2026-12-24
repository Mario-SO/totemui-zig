const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const testing = dvui.testing;
const Reading = totemui.readouts.dialog.Reading;

const Scene = struct {
    var open = false;
    var width: f32 = 340;
    var rows: usize = 1;
    var behind: usize = 0;
    var removed: usize = 0;
    var nested = false;

    fn reset() void {
        open = false;
        width = 340;
        rows = 1;
        behind = 0;
        removed = 0;
        nested = false;
    }

    fn frame() !dvui.App.Result {
        const page = totemui.kit.layout.column(@src(), .{ .gap = 4 }, .{});
        defer page.deinit();
        if (totemui.button(@src(), .{ .action = "ASK" }, .{ .tag = "ask" }).clicked != null) open = true;
        if (totemui.button(@src(), .{ .action = "BEHIND" }, .{ .tag = "behind" }).clicked != null) behind += 1;
        const dialog = totemui.dialog(@src(), .{
            .title = "ERASE",
            .open = &open,
            .width = width,
            .actions = .plain(drawActions),
        }, .{ .tag = "dialog" }) orelse return .ok;
        defer dialog.deinit();
        for (0..rows) |i| totemui.kit.text.draw(@src(), "Really?", .{ .color = totemui.theme.tone(.paper), .line = 16 }, .{ .id_extra = i });
        const inner = totemui.dialog(@src(), .{ .title = "SURE", .open = &nested }, .{ .tag = "inner" }) orelse return .ok;
        inner.deinit();
        return .ok;
    }

    fn drawActions(_: Reading) void {
        if (totemui.button(@src(), .{ .action = "YES" }, .{ .tag = "yes" }).clicked == null) return;
        removed += 1;
        open = false;
    }
};

fn focused(tag: []const u8) !bool {
    return dvui.focusedWidgetId() == (try testing.tagGet(tag)).id;
}

fn ask() !void {
    try support.click("ask", Scene.frame);
    try support.settle(Scene.frame);
    try std.testing.expect(Scene.open);
}

fn pointAt(x: f32, y: f32) !void {
    const s = dvui.windowNaturalScale();
    _ = try dvui.currentWindow().addEventMouseMotion(.{ .pt = .{ .x = x * s, .y = y * s } });
}

test "a dialog opens in the middle, as high as its content" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try ask();
    const size = try support.sizeOf("dialog");
    const buttons = 21 + 2 * 3;
    try std.testing.expectEqual(dvui.Size{ .w = 340, .h = 1 + 19 + 12 + 16 + 12 + buttons + 8 + 1 }, size);
    const s = dvui.windowNaturalScale();
    const corner = (try testing.tagGet("dialog")).rect.topLeft();
    try std.testing.expectEqual(430, corner.x / s);
    try std.testing.expectEqual(@round((900 - size.h) / 2), corner.y / s);
}

test "a dialog takes the focus, closes three ways and gives the focus back" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    for (0..3) |way| {
        try ask();
        try std.testing.expect(try focused("dialog close"));
        switch (way) {
            0 => try support.tap(.escape, Scene.frame),
            1 => {
                try pointAt(5, 5);
                try testing.click(.left);
                _ = try support.step(Scene.frame);
            },
            else => try support.click("dialog close", Scene.frame),
        }
        try support.settle(Scene.frame);
        try std.testing.expect(!Scene.open);
        try std.testing.expect(try focused("ask"));
    }
}

test "the opener can close a dialog from outside" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try ask();
    Scene.open = false;
    try support.settle(Scene.frame);
    try std.testing.expect(try focused("ask"));
}

test "only a press and a release outside close a dialog" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try ask();
    const Way = struct { from: dvui.Point, to: dvui.Point };
    const outside: dvui.Point = .{ .x = 5, .y = 5 };
    const inside: dvui.Point = .{ .x = 600, .y = 446 };
    for ([_]Way{ .{ .from = inside, .to = outside }, .{ .from = outside, .to = inside } }) |way| {
        try pointAt(way.from.x, way.from.y);
        try support.press();
        _ = try support.step(Scene.frame);
        try pointAt(way.to.x, way.to.y);
        try support.release();
        try support.settle(Scene.frame);
        try std.testing.expect(Scene.open);
    }
}

test "nothing behind a dialog reacts, and Tab stays inside" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try ask();
    try support.tap(.tab, Scene.frame);
    try std.testing.expect(try focused("yes"));
    // DVUI goes around by way of no focus at all.
    try support.tap(.tab, Scene.frame);
    try std.testing.expectEqual(null, dvui.focusedWidgetId());
    try support.tap(.tab, Scene.frame);
    try std.testing.expect(try focused("dialog close"));

    try support.click("behind", Scene.frame);
    try support.settle(Scene.frame);
    try std.testing.expectEqual(0, Scene.behind);
    try std.testing.expect(!Scene.open);
    try support.click("behind", Scene.frame);
    try std.testing.expectEqual(1, Scene.behind);
}

test "an action closes a dialog from its keyboard" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try ask();
    try support.tap(.tab, Scene.frame);
    try support.tap(.enter, Scene.frame);
    try support.settle(Scene.frame);
    try std.testing.expectEqual(1, Scene.removed);
    try std.testing.expect(!Scene.open);
    try std.testing.expect(try focused("ask"));
}

test "a dialog leaves room around itself and scrolls what does not fit" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    Scene.width = 5000;
    Scene.rows = 200;
    try support.settle(Scene.frame);
    try ask();
    try std.testing.expectEqual(dvui.Size{ .w = 1200 - 24, .h = 900 - 24 }, try support.sizeOf("dialog"));
}

test "Escape closes the innermost dialog only" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try ask();
    Scene.nested = true;
    try support.settle(Scene.frame);
    try std.testing.expect(try focused("inner close"));
    // Without children there is nothing but the title.
    try std.testing.expectEqual(1 + 19 + 1, (try support.sizeOf("inner")).h);
    try support.tap(.escape, Scene.frame);
    try support.settle(Scene.frame);
    try std.testing.expect(!Scene.nested and Scene.open);
    try std.testing.expect(try focused("dialog close"));
}

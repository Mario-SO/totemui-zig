const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Wheel = struct {
    const items = [_]totemui.signals.wheel_selector.Item{
        .{ .id = "n", .label = "N" }, .{ .id = "e", .label = "E" },
        .{ .id = "s", .label = "S" }, .{ .id = "w", .label = "W", .pinned = true },
    };
    var value: []const u8 = "n";
    var aimed: ?[]const u8 = null;
    var committed: ?totemui.Commit([]const u8) = null;
    var slots = true;
    var disabled = false;

    fn frame() !dvui.App.Result {
        const result = totemui.wheelSelector(@src(), .{
            .label = "Heading",
            .items = &items,
            .value = &value,
            .disabled = disabled,
            .om = .{ .slots = slots, .caption = true },
        }, .{ .tag = "wheel" });
        aimed = if (result.reading.aimed) |item| item.id else null;
        if (result.commit) |commit| committed = commit;
        return .ok;
    }

    fn start() !dvui.testing {
        value = "n";
        committed = null;
        slots = true;
        disabled = false;
        const stage = try support.open();
        try support.settle(frame);
        return stage;
    }
};

test "the needle aims at the pointer, and a release picks" {
    var stage = try Wheel.start();
    defer stage.deinit();
    try std.testing.expectEqual(dvui.Size{ .w = 254, .h = 192 }, try support.sizeOf("wheel"));
    try support.moveTo("wheel", 220, 96);
    _ = try support.step(Wheel.frame);
    try std.testing.expectEqualStrings("e", Wheel.aimed.?);
    try std.testing.expectEqualStrings("n", Wheel.value);
    // The hub has no direction.
    try support.moveTo("wheel", 128, 97);
    _ = try support.step(Wheel.frame);
    try std.testing.expectEqual(null, Wheel.aimed);

    try support.press();
    _ = try support.step(Wheel.frame);
    // The aim keeps following a drag that leaves the wheel.
    try support.moveTo("wheel", 127, 400);
    _ = try support.step(Wheel.frame);
    try std.testing.expectEqualStrings("s", Wheel.aimed.?);
    try std.testing.expectEqualStrings("n", Wheel.value);
    try support.release();
    _ = try support.step(Wheel.frame);
    try std.testing.expectEqualStrings("s", Wheel.value);
    try std.testing.expectEqual(null, Wheel.aimed);
    try std.testing.expectEqual(.pointer, Wheel.committed.?.source);
}

test "leaving the wheel puts the needle back, and a release on the hub picks nothing" {
    var stage = try Wheel.start();
    defer stage.deinit();
    try support.moveTo("wheel", 20, 96);
    _ = try support.step(Wheel.frame);
    try std.testing.expectEqualStrings("w", Wheel.aimed.?);
    try support.moveTo("wheel", 20, 300);
    _ = try support.step(Wheel.frame);
    try std.testing.expectEqual(null, Wheel.aimed);

    try support.moveTo("wheel", 20, 96);
    try support.press();
    _ = try support.step(Wheel.frame);
    try support.moveTo("wheel", 127, 96);
    try support.release();
    _ = try support.step(Wheel.frame);
    try std.testing.expectEqualStrings("n", Wheel.value);
    try std.testing.expectEqual(null, Wheel.committed);
}

test "keys go around, and take the needle from a resting pointer" {
    var stage = try Wheel.start();
    defer stage.deinit();
    try support.moveTo("wheel", 220, 96);
    _ = try support.step(Wheel.frame);
    try support.focus("wheel", Wheel.frame);
    try support.tap(.left, Wheel.frame);
    try std.testing.expectEqualStrings("w", Wheel.value);
    try std.testing.expectEqual(null, Wheel.aimed);
    try std.testing.expectEqual(.keyboard, Wheel.committed.?.source);
    try support.tap(.up, Wheel.frame);
    try std.testing.expectEqualStrings("n", Wheel.value);
    try support.tap(.end, Wheel.frame);
    try std.testing.expectEqualStrings("w", Wheel.value);
    try support.tap(.home, Wheel.frame);
    try std.testing.expectEqualStrings("n", Wheel.value);
}

test "without slots the wheel is as big as its dial, around the same hub" {
    var stage = try Wheel.start();
    defer stage.deinit();
    Wheel.slots = false;
    try support.settle(Wheel.frame);
    try std.testing.expectEqual(dvui.Size{ .w = 112, .h = 127 }, try support.sizeOf("wheel"));
    try support.moveTo("wheel", 100, 57);
    _ = try support.step(Wheel.frame);
    try std.testing.expectEqualStrings("e", Wheel.aimed.?);
}

test "a disabled wheel neither aims nor turns" {
    var stage = try Wheel.start();
    defer stage.deinit();
    Wheel.disabled = true;
    try support.settle(Wheel.frame);
    try support.moveTo("wheel", 220, 96);
    try dvui.testing.click(.left);
    _ = try support.step(Wheel.frame);
    try std.testing.expectEqual(null, Wheel.aimed);
    try std.testing.expectEqualStrings("n", Wheel.value);
}

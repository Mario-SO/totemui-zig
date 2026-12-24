const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const testing = dvui.testing;

const Scene = struct {
    var bank: f64 = 0;
    var commits: usize = 0;
    var source: totemui.Source = .text;
    var disabled = false;
    var maximal = false;

    fn reset() void {
        bank = 0;
        commits = 0;
        disabled = false;
        maximal = false;
    }

    fn frame() !dvui.App.Result {
        const block = totemui.kit.layout.column(@src(), .{}, .{ .tag = "block" });
        defer block.deinit();
        const result = totemui.stepper(@src(), .{
            .label = "Bank",
            .value = &bank,
            .max = 0.3,
            .step = 0.1,
            .default_value = 0,
            .disabled = disabled,
            .om = if (maximal) .{
                .label = .on,
                .limits = .on,
                .default = .on,
                .delta = .{ .with = .{ .baseline = 0 } },
                .binding = .{ .with = .{ .input = .key, .keys = &.{"K"} } },
            } else .{},
        }, .{ .tag = "bank" });
        if (result.commit) |commit| {
            commits += 1;
            source = commit.source;
            try std.testing.expectEqual(bank, commit.value);
            try std.testing.expectEqual(bank, result.reading.value);
        }
        return .ok;
    }

    fn more() !void {
        const size = try support.sizeOf("bank");
        try support.moveTo("bank", size.w - 27, 13);
        try testing.click(.left);
        _ = try support.step(frame);
        _ = try support.step(frame);
    }

    fn less() !void {
        try support.moveTo("bank", 27, 13);
        try testing.click(.left);
        _ = try support.step(frame);
        _ = try support.step(frame);
    }
};

test "the buttons step and stop at the limits" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try Scene.less();
    try std.testing.expectEqual(0, Scene.commits);
    for (0..2) |_| try Scene.more();
    try std.testing.expectEqual(0.2, Scene.bank);
    // Without the error that 0.1 three times over would have.
    for (0..3) |_| try Scene.more();
    try std.testing.expectEqual(0.3, Scene.bank);
    try std.testing.expectEqual(3, Scene.commits);
    try std.testing.expectEqual(.pointer, Scene.source);
    try Scene.less();
    try std.testing.expectEqual(0.2, Scene.bank);
}

test "a held Enter steps once" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    try support.settle(Scene.frame);
    try Scene.more();
    try support.hold(.enter, .none);
    _ = try support.step(Scene.frame);
    _ = try stage.window.addEventKey(.{ .code = .enter, .mod = .none, .action = .repeat });
    _ = try support.step(Scene.frame);
    try support.letGo(.enter);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(0.2, Scene.bank);
    try std.testing.expectEqual(.keyboard, Scene.source);
}

test "a disabled stepper stays, and its parts have their places" {
    var stage = try support.open();
    defer stage.deinit();
    Scene.reset();
    Scene.disabled = true;
    try support.settle(Scene.frame);
    try Scene.more();
    try std.testing.expectEqual(0, Scene.bank);
    // Buttons of 54px around a value, 6px apart.
    try std.testing.expectEqual(dvui.Size{ .w = 2 * 54 + 2 * 6 + 12, .h = 27 }, try support.sizeOf("block"));
    Scene.maximal = true;
    try support.settle(Scene.frame);
    try std.testing.expectEqual(135, (try support.sizeOf("block")).h);
}

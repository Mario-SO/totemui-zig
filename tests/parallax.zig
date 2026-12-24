const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Scene = struct {
    var clock: totemui.Clock = .init(.fps60);
    var clicks: usize = 0;
    var interactive = true;

    fn frame() !dvui.App.Result {
        const field = totemui.parallax(@src(), .{ .clock = &clock, .travel = 4 }, .{
            .tag = "field",
            .min_size_content = .{ .w = 201, .h = 101 },
        });
        defer field.deinit();
        const layer = totemui.layer(@src(), .{ .depth = 1, .interactive = interactive }, .{});
        defer layer.deinit();
        if (totemui.button(@src(), .{ .action = "GO" }, .{ .tag = "go" }).clicked != null) clicks += 1;
        return .ok;
    }
};

test "a layer moves by whole pixels, and returns when the pointer leaves" {
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    const rest = (try dvui.testing.tagGet("go")).rect;
    try support.moveTo("field", 200, 50);
    for (0..3) |_| _ = try support.step(Scene.frame);
    const moved = (try dvui.testing.tagGet("go")).rect;
    try std.testing.expectEqual(4 * dvui.windowNaturalScale(), moved.x - rest.x);
    try std.testing.expectEqual(0, moved.y - rest.y);

    try support.moveTo("field", 600, 500);
    for (0..3) |_| _ = try support.step(Scene.frame);
    try std.testing.expectEqual(rest, (try dvui.testing.tagGet("go")).rect);
}

test "a decorative layer ignores the pointer" {
    var stage = try support.open();
    defer stage.deinit();
    defer Scene.interactive = true;
    Scene.clicks = 0;
    try support.settle(Scene.frame);
    try support.click("go", Scene.frame);
    try std.testing.expectEqual(1, Scene.clicks);
    Scene.interactive = false;
    try support.click("go", Scene.frame);
    try std.testing.expectEqual(1, Scene.clicks);
}

/// Whatever reads the pointer without a `Control`.
const Mixed = struct {
    var clock: totemui.Clock = .init(.fps60);
    var interactive = true;
    var buffer: [16]u8 = @splat(0);
    var ran = false;
    var log_id: dvui.Id = .zero;

    const commands: [12]totemui.signals.command_menu.Command = commands: {
        var list: [12]totemui.signals.command_menu.Command = undefined;
        for (&list, 0..) |*command, i| command.* = .{ .id = &.{'a' + i}, .label = "RUN" };
        break :commands list;
    };
    const lines: [12]totemui.readouts.log.Entry = lines: {
        var entries: [12]totemui.readouts.log.Entry = undefined;
        for (&entries, 0..) |*entry, i| entry.* = .{ .id = i, .text = "LINE" };
        break :lines entries;
    };

    fn frame() !dvui.App.Result {
        const field = totemui.parallax(@src(), .{ .clock = &clock }, .{ .min_size_content = .{ .w = 600, .h = 600 } });
        defer field.deinit();
        const layer = totemui.layer(@src(), .{ .depth = 0, .interactive = interactive }, .{});
        defer layer.deinit();
        const column = totemui.kit.layout.column(@src(), .{ .gap = 20 }, .{});
        defer column.deinit();
        _ = totemui.textInput(@src(), .{
            .label = "Name",
            .value = .{ .buffer = &buffer },
            .om = .{ .label = .on },
        }, .{ .tag = "input" });
        const menu = totemui.commandMenu(@src(), .{ .label = "Run", .commands = &commands }, .{ .tag = "menu" });
        if (menu.selected != null) ran = true;
        var rate: []const u8 = "a";
        _ = totemui.dropdown(@src(), .{
            .label = "RATE",
            .value = &rate,
            .options = &.{.{ .id = "a", .label = "ALPHA" }},
            .om = .{ .label = .on },
        }, .{ .tag = "rate" });
        totemui.log(@src(), .{ .label = "Log", .entries = &lines, .lines = 3 }, .{ .tag = "log" });
        var view: []const u8 = "a";
        const tabs = totemui.tabs(@src(), .{ .label = "Views", .tabs = &.{.{ .id = "a", .label = "A" }}, .value = &view }, .{ .tag = "tabs" });
        defer tabs.deinit();
        totemui.label(@src(), .{ .text = "PANEL" }, .{});
        return .ok;
    }

    /// Click somewhere around a tagged control. Returns whether anything took the focus.
    fn clicked(tag: []const u8, x: f32, y: f32) !bool {
        dvui.focusWidget(null, null, null);
        _ = try support.step(frame);
        try support.moveTo(tag, x, y);
        try dvui.testing.click(.left);
        for (0..2) |_| _ = try support.step(frame);
        return dvui.focusedWidgetId() != null;
    }
};

fn scrolled() f32 {
    const id = (dvui.testing.tagGet("log") catch unreachable).id;
    return totemui.readouts.log.scrollOf(id).?.viewport.y;
}

test "nothing on a decorative layer takes the pointer" {
    var stage = try support.open();
    defer stage.deinit();
    for ([_]bool{ true, false }) |interactive| {
        Mixed.interactive = interactive;
        Mixed.ran = false;
        try support.settle(Mixed.frame);
        // The text, its label, a command, the label of a list, a log and the panel under tabs.
        try std.testing.expectEqual(interactive, try Mixed.clicked("input", 4, 4));
        try std.testing.expectEqual(interactive, try Mixed.clicked("input", 4, -28));
        try std.testing.expectEqual(interactive, try Mixed.clicked("menu", 4, 4));
        _ = try Mixed.clicked("menu", 10, 35);
        try std.testing.expectEqual(interactive, Mixed.ran);
        try std.testing.expectEqual(interactive, try Mixed.clicked("rate", 4, -12));
        try std.testing.expectEqual(interactive, try Mixed.clicked("log", 10, 10));
        // Its scroll bar, over the handle: the log follows the end.
        const bar = (try support.sizeOf("log")).w - 5;
        try std.testing.expectEqual(interactive, try Mixed.clicked("log", bar, 40));
        const before = scrolled();
        _ = try Mixed.clicked("log", bar, 2);
        try std.testing.expectEqual(interactive, scrolled() != before);
        try std.testing.expectEqual(interactive, try Mixed.clicked("tabs", 4, 34));
    }
}

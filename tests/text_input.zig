const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const testing = dvui.testing;

const Scene = struct {
    var buffer: [8]u8 = @splat(0);
    var disabled = false;
    var maximal = false;
    var commits: usize = 0;
    var last: [8]u8 = undefined;
    var last_len: usize = 0;
    var submitted: usize = 0;
    var moved: usize = 0;
    var result: totemui.signals.text_input.Result = undefined;

    fn reset(text: []const u8) void {
        buffer = @splat(0);
        @memcpy(buffer[0..text.len], text);
        disabled = false;
        maximal = false;
        commits = 0;
        submitted = 0;
        moved = 0;
    }

    fn frame() !dvui.App.Result {
        const column = totemui.kit.layout.column(@src(), .{ .gap = 10 }, .{});
        defer column.deinit();
        result = totemui.textInput(@src(), .{
            .label = "Message",
            .value = .{ .buffer = &buffer },
            .disabled = disabled,
            .om = if (maximal) .{
                .label = .on,
                .shortcut = .{ .with = .{ .input = .key, .keys = &.{"ENTER"} } },
                .token_count = .{ .with = .{ .current = 18, .total = 100 } },
                .mode = .{ .text = "DRAFT" },
                .budget = .{ .with = .{ .value = 18 } },
                .target = .{ .text = "TOTEMUI" },
                .last_submission = .{ .with = .{ .value = .{ .elapsed = 0 } } },
            } else .{},
        }, .{ .tag = "input" });
        if (result.commit) |commit| {
            commits += 1;
            @memcpy(last[0..commit.value.len], commit.value);
            last_len = commit.value.len;
        }
        if (result.submitted) submitted += 1;
        if (result.selection_changed) moved += 1;
        _ = totemui.button(@src(), .{ .action = "OTHER" }, .{ .tag = "other" });
        return .ok;
    }

    fn write(text: []const u8) !void {
        try testing.writeText(text);
        _ = try support.step(frame);
    }

    fn value() []const u8 {
        return std.mem.sliceTo(&buffer, 0);
    }
};

test "typing edits the text, and Enter commits it once" {
    Scene.reset("AB");
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try std.testing.expectEqual(.ready, Scene.result.reading.status);

    // The keyboard selects everything, so typing replaces it.
    try support.focus("input", Scene.frame);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(totemui.signals.text_input.Selection{ .start = 0, .end = 2 }, Scene.result.selection);
    try std.testing.expectEqual(.ready, Scene.result.reading.status);
    try Scene.write("GO");
    try std.testing.expectEqualStrings("GO", Scene.value());
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(.draft, Scene.result.reading.status);
    try std.testing.expectEqual(0, Scene.commits);

    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqual(1, Scene.commits);
    try std.testing.expectEqual(1, Scene.submitted);
    try std.testing.expectEqualStrings("GO", Scene.last[0..Scene.last_len]);
    // The text did not change since, so Enter only submits.
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqual(1, Scene.commits);
    try std.testing.expectEqual(2, Scene.submitted);
}

test "leaving commits an edit, unless the text is the same again" {
    Scene.reset("AB");
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try support.focus("input", Scene.frame);
    try support.tap(.end, Scene.frame);
    try Scene.write("C");
    try support.tap(.backspace, Scene.frame);
    try support.click("other", Scene.frame);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(0, Scene.commits);

    try support.focus("input", Scene.frame);
    try support.tap(.end, Scene.frame);
    try Scene.write("C");
    try support.click("other", Scene.frame);
    _ = try support.step(Scene.frame);
    try std.testing.expectEqual(1, Scene.commits);
    try std.testing.expectEqualStrings("ABC", Scene.last[0..Scene.last_len]);
    try std.testing.expectEqual(0, Scene.submitted);
}

test "a click on the edge or the label reaches the text" {
    Scene.reset("AB");
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    // The control starts 11px inside of the field.
    try support.moveTo("input", -6, -6);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    _ = try support.step(Scene.frame);
    try testing.expectFocused("input");
    try std.testing.expect(Scene.result.selection.empty());
    try support.click("other", Scene.frame);

    Scene.maximal = true;
    try support.settle(Scene.frame);
    try support.moveTo("input", 0, -30);
    try testing.click(.left);
    _ = try support.step(Scene.frame);
    try testing.expectFocused("input");
}

test "the buffer is the longest text, and the selection is reported" {
    Scene.reset("");
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try support.focus("input", Scene.frame);
    try Scene.write("ABCDEFGHIJ");
    try std.testing.expect(Scene.value().len <= Scene.buffer.len);
    try std.testing.expect(std.mem.startsWith(u8, "ABCDEFGHIJ", Scene.value()));
    try std.testing.expect(Scene.value().len >= Scene.buffer.len - 1);
    _ = try support.step(Scene.frame);
    const before = Scene.moved;
    try support.tap(.home, Scene.frame);
    try std.testing.expectEqual(before + 1, Scene.moved);
    try std.testing.expectEqual(totemui.signals.text_input.Selection{}, Scene.result.selection);
}

test "Enter that ends a composition does not commit" {
    Scene.reset("");
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try support.focus("input", Scene.frame);
    _ = try stage.window.addEventText(.{ .text = "ni", .selected = true });
    _ = try support.step(Scene.frame);
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqual(0, Scene.submitted);
    try std.testing.expectEqual(0, Scene.commits);
    try Scene.write("N");
    try std.testing.expectEqualStrings("N", Scene.value());
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqual(1, Scene.commits);
}

test "a disabled input is locked" {
    Scene.reset("AB");
    Scene.disabled = true;
    var stage = try support.open();
    defer stage.deinit();
    try support.settle(Scene.frame);
    try support.click("input", Scene.frame);
    try Scene.write("C");
    try support.tap(.enter, Scene.frame);
    try std.testing.expectEqualStrings("AB", Scene.value());
    try std.testing.expectEqual(.locked, Scene.result.reading.status);
    try std.testing.expectEqual(0, Scene.commits + Scene.submitted);
}

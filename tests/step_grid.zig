const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;

const Beat = struct {
    var rows: [2][8]bool = undefined;
    var disabled = false;
    var swapped = false;
    /// Another pattern in the same place, as when a song changes.
    var other: ?totemui.signals.step_grid.Pattern = null;
    var commits: std.ArrayList(totemui.Source) = .empty;

    const tracks = [_]totemui.signals.step_grid.Track{
        .{ .id = "k", .label = "KCK", .name = "KICK" },
        .{ .id = "s", .label = "SNR", .tone = .pink },
        .{ .id = "h", .label = "HAT" },
        .{ .id = "c", .label = "CLP" },
    };

    fn frame() !dvui.App.Result {
        const result = totemui.stepGrid(@src(), .{
            .label = "Steps",
            .tracks = if (swapped) &.{ tracks[1], tracks[0] } else tracks[0..if (other) |pattern| pattern.len else 2],
            .value = other orelse &.{ &rows[0], &rows[1] },
            .step = 2,
            .disabled = disabled,
            .om = .{ .lamps = true, .playhead = true },
        }, .{ .tag = "steps" });
        if (result.commit) |commit| try commits.append(std.testing.allocator, commit.source);
        return .ok;
    }

    fn start() !dvui.testing {
        rows = @splat(@splat(false));
        disabled = false;
        other = null;
        swapped = false;
        const stage = try support.open();
        try support.settle(frame);
        return stage;
    }

    fn finish(stage: *dvui.testing) void {
        commits.deinit(std.testing.allocator);
        commits = .empty;
        stage.deinit();
    }

    /// The middle of a cell.
    fn moveTo(row: f32, column: f32) !void {
        try support.moveTo("steps", column * 16 + 7, row * 16 + 7);
    }

    fn press(row: f32, column: f32) !void {
        try moveTo(row, column);
        try support.press();
        _ = try support.step(frame);
    }

    fn expect(kick: *const [8]u8, snare: *const [8]u8) !void {
        var text: [2][8]u8 = undefined;
        for (&text, rows) |*line, row| for (line, row) |*character, on| {
            character.* = if (on) '1' else '0';
        };
        try std.testing.expectEqualStrings(kick, &text[0]);
        try std.testing.expectEqualStrings(snare, &text[1]);
    }
};

test "one stroke paints one state across cells and commits once" {
    var stage = try Beat.start();
    defer Beat.finish(&stage);
    try std.testing.expectEqual(dvui.Size{ .w = 128, .h = 32 }, try support.sizeOf("steps"));
    try Beat.press(1, 0);
    try Beat.expect("00000000", "10000000");
    // A fast drag skips the cells in between, and starts in the same frame that it ends.
    try Beat.moveTo(1, 4);
    try support.release();
    _ = try support.step(Beat.frame);
    try Beat.expect("00000000", "11111000");
    try Beat.press(1, 1);
    try support.release();
    _ = try support.step(Beat.frame);
    try Beat.expect("00000000", "10111000");
    try std.testing.expectEqualSlices(totemui.Source, &.{ .pointer, .pointer }, Beat.commits.items);
}

test "Escape restores the pattern in the middle of a stroke" {
    var stage = try Beat.start();
    defer Beat.finish(&stage);
    try Beat.press(0, 0);
    try Beat.moveTo(0, 3);
    _ = try support.step(Beat.frame);
    try Beat.expect("11110000", "00000000");
    try support.tap(.escape, Beat.frame);
    try Beat.expect("00000000", "00000000");
    try Beat.moveTo(0, 6);
    try support.release();
    _ = try support.step(Beat.frame);
    try Beat.expect("00000000", "00000000");
    try std.testing.expectEqual(0, Beat.commits.items.len);
}

test "the arrows walk, and Space and Enter toggle" {
    var stage = try Beat.start();
    defer Beat.finish(&stage);
    try support.focus("steps", Beat.frame);
    try support.tap(.up, Beat.frame);
    try support.tap(.right, Beat.frame);
    try support.tap(.space, Beat.frame);
    try Beat.expect("01000000", "00000000");
    try support.tap(.down, Beat.frame);
    try support.tap(.end, Beat.frame);
    try support.tap(.enter, Beat.frame);
    try Beat.expect("01000000", "00000001");
    try support.tap(.home, Beat.frame);
    try support.tap(.space, Beat.frame);
    try support.tap(.space, Beat.frame);
    try Beat.expect("01000000", "00000001");
    try std.testing.expectEqualSlices(totemui.Source, &.{ .keyboard, .keyboard, .keyboard, .keyboard }, Beat.commits.items);
}

test "the whole grid is one tab stop, and a press moves it" {
    var stage = try Beat.start();
    defer Beat.finish(&stage);
    try Beat.press(1, 5);
    try support.release();
    _ = try support.step(Beat.frame);
    try support.tap(.right, Beat.frame);
    try support.tap(.space, Beat.frame);
    try Beat.expect("00000000", "00000110");
    // There is nothing else on the page, so Tab comes back to the same cell.
    try support.tap(.tab, Beat.frame);
    try support.tap(.tab, Beat.frame);
    try support.tap(.space, Beat.frame);
    try Beat.expect("00000000", "00000100");
}

test "a disabled grid drops the stroke it was in" {
    var stage = try Beat.start();
    defer Beat.finish(&stage);
    try Beat.press(0, 0);
    Beat.disabled = true;
    _ = try support.step(Beat.frame);
    try Beat.expect("00000000", "00000000");
    try support.release();
    _ = try support.step(Beat.frame);
    try Beat.press(0, 0);
    try Beat.expect("00000000", "00000000");
}

test "a pattern of another shape ends the stroke without a trace" {
    var stage = try Beat.start();
    defer Beat.finish(&stage);
    var short: [2][4]bool = @splat(@splat(false));
    try Beat.press(0, 7);
    Beat.other = &.{ &short[0], &short[1] };
    try Beat.moveTo(1, 0);
    _ = try support.step(Beat.frame);
    try support.release();
    _ = try support.step(Beat.frame);
    try std.testing.expectEqual(@as([2][4]bool, @splat(@splat(false))), short);

    // As many cells as before, in another arrangement.
    Beat.other = null;
    try support.settle(Beat.frame);
    try Beat.press(0, 0);
    var square: [4][4]bool = @splat(@splat(true));
    Beat.other = &.{ &square[0], &square[1], &square[2], &square[3] };
    _ = try support.step(Beat.frame);
    try support.tap(.escape, Beat.frame);
    try support.release();
    _ = try support.step(Beat.frame);
    try std.testing.expectEqual(@as([4][4]bool, @splat(@splat(true))), square);
    try std.testing.expectEqual(0, Beat.commits.items.len);
}

test "the focus stays with its track when the tracks change order" {
    var stage = try Beat.start();
    defer Beat.finish(&stage);
    try support.focus("steps", Beat.frame);
    Beat.swapped = true;
    try support.tap(.space, Beat.frame);
    // The kick has moved to the second row.
    try Beat.expect("00000000", "10000000");
    // Tab comes back to it.
    for (0..2) |_| try support.tap(.tab, Beat.frame);
    try support.tap(.space, Beat.frame);
    try Beat.expect("00000000", "00000000");
}

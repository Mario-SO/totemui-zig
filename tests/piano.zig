const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const Event = totemui.signals.piano.Event;

const Keys = struct {
    var disabled = false;
    var events: std.ArrayList(Event) = .empty;
    var notes: usize = 0;

    fn frame() !dvui.App.Result {
        const result = totemui.piano(@src(), .{
            .label = "Keys",
            .from = 61,
            .to = 70,
            .active = &.{64},
            .cell = 20,
            .disabled = disabled,
        }, .{ .tag = "keys" });
        try events.appendSlice(std.testing.allocator, result.events);
        notes = result.reading.notes.len;
        return .ok;
    }

    fn start() !dvui.testing {
        disabled = false;
        const stage = try support.open();
        try support.settle(frame);
        return stage;
    }

    fn finish(stage: *dvui.testing) void {
        events.deinit(std.testing.allocator);
        events = .empty;
        stage.deinit();
    }

    fn touch(button: dvui.enums.Button, action: dvui.Event.Mouse.Action, x: f32) !void {
        const target = try dvui.testing.tagGet("keys");
        const window = dvui.currentWindow();
        const s = dvui.windowNaturalScale();
        _ = try window.addEventPointer(.{ .button = button, .action = action, .xynorm = .{
            .x = (target.rect.x + x * s) / window.rect_pixels.w,
            .y = (target.rect.y + 60 * s) / window.rect_pixels.h,
        } });
    }

    fn expect(expected: []const Event) !void {
        try std.testing.expectEqualDeep(expected, events.items);
    }
};

fn on(note: u7, source: totemui.Source, velocity: f64) Event {
    return .{ .on = .{ .note = note, .source = source, .velocity = velocity } };
}

test "a drag slides between keys and leaves nothing sounding" {
    var stage = try Keys.start();
    defer Keys.finish(&stage);
    // Black ends bring in their neighbors: seven white keys from C4 to B4.
    try std.testing.expectEqual(dvui.Size{ .w = 140, .h = 72 }, try support.sizeOf("keys"));
    try std.testing.expectEqual(1, Keys.notes);
    try support.moveTo("keys", 9, 71);
    try support.press();
    _ = try support.step(Keys.frame);
    try std.testing.expectEqual(2, Keys.notes);
    try support.moveTo("keys", 29, 71);
    _ = try support.step(Keys.frame);
    try support.moveTo("keys", 29, 300);
    _ = try support.step(Keys.frame);
    try support.release();
    _ = try support.step(Keys.frame);
    try Keys.expect(&.{ on(60, .pointer, 1), .{ .off = 60 }, on(62, .pointer, 1), .{ .off = 62 } });
}

test "every finger holds a note of its own" {
    var stage = try Keys.start();
    defer Keys.finish(&stage);
    try Keys.touch(.touch0, .press, 10);
    _ = try support.step(Keys.frame);
    try Keys.touch(.touch1, .press, 90);
    _ = try support.step(Keys.frame);
    try std.testing.expectEqual(3, Keys.notes);
    try Keys.touch(.touch0, .release, 10);
    _ = try support.step(Keys.frame);
    try std.testing.expectEqual(2, Keys.notes);
    try Keys.touch(.touch1, .release, 90);
    _ = try support.step(Keys.frame);
    try Keys.expect(&.{ on(60, .pointer, 0.88), on(67, .pointer, 0.88), .{ .off = 60 }, .{ .off = 67 } });
}

test "keys play while Space is down, without repeats" {
    var stage = try Keys.start();
    defer Keys.finish(&stage);
    try support.focus("keys", Keys.frame);
    try support.tap(.right, Keys.frame);
    // An octave up leads off the piano.
    try support.tap(.up, Keys.frame);
    try support.hold(.space, .none);
    _ = try support.step(Keys.frame);
    _ = try dvui.currentWindow().addEventKey(.{ .code = .space, .mod = .none, .action = .repeat });
    _ = try support.step(Keys.frame);
    try Keys.expect(&.{on(61, .keyboard, 0.8)});
    Keys.disabled = true;
    _ = try support.step(Keys.frame);
    try Keys.expect(&.{ on(61, .keyboard, 0.8), .{ .off = 61 } });
}

test "moving on releases the note" {
    var stage = try Keys.start();
    defer Keys.finish(&stage);
    try support.focus("keys", Keys.frame);
    try support.tap(.end, Keys.frame);
    try support.hold(.enter, .none);
    _ = try support.step(Keys.frame);
    try support.tap(.home, Keys.frame);
    _ = try support.step(Keys.frame);
    try Keys.expect(&.{ on(71, .keyboard, 0.8), .{ .off = 71 } });
}

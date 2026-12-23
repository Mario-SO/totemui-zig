//! The recipes, the board and the parallax page: what their parts do to each other.
const std = @import("std");
const totemui = @import("totemui");
const gallery = @import("gallery");
const support = @import("support.zig");

const dvui = totemui.dvui;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

const Scene = struct {
    var app: gallery.App = .{};

    fn frame() !dvui.App.Result {
        gallery.frame(&app);
        return .ok;
    }
};
const frame = Scene.frame;
const recipes = &Scene.app.views.recipes;
const parallax = &Scene.app.views.parallax;

/// A window that shows all of a view.
fn open(view: gallery.View) !dvui.testing {
    const stage = try support.openAt(.{ .w = 1300, .h = 2300 });
    gallery.init();
    Scene.app = .{ .view = view };
    // The scope sweeps forever, so there is nothing to wait for.
    try steps(6);
    return stage;
}

fn steps(count: usize) !void {
    for (0..count) |_| _ = try support.step(frame);
}

/// Click a point inside a tagged control.
fn clickAt(tag: []const u8, x: f32, y: f32) !void {
    try support.moveTo(tag, x, y);
    try dvui.testing.click(.left);
    try steps(1);
}

fn exists(tag: []const u8) bool {
    const found = dvui.tagGet(tag) orelse return false;
    return found.visible;
}

test "the channel strip and the parameter monitor turn the same gain" {
    var stage = try open(.recipes);
    defer stage.deinit();
    const level = &recipes.own.level;
    try clickAt("recipe-gain", 0, 10);
    try expectEqual(0, level.gain);
    try expectEqual(0, level.samples[level.samples.len - 1]);
    try expectEqual(42, level.samples[0]);
    try support.focus("recipe-encoder", frame);
    try support.tap(.up, frame);
    try expect(level.gain > 0);
    try expectEqual(level.gain, level.samples[level.samples.len - 1]);
    // The recipes keep their state to themselves.
    try expectEqual(70, Scene.app.shared.level.gain);
}

test "the monitor, the output and the budget" {
    var stage = try open(.recipes);
    defer stage.deinit();
    try support.click("recipe-monitor", frame);
    try expect(!recipes.monitor);
    try clickAt("recipe-output", 0, 10);
    try expectEqual(0, recipes.own.level.output);
    const tokens = try support.sizeOf("recipe-tokens");
    try clickAt("recipe-tokens", tokens.w - 8, tokens.h / 2);
    try expectEqual(800, recipes.own.count.used);
}

test "the sample plays in its loop until something is moved" {
    var stage = try open(.recipes);
    defer stage.deinit();
    const timeline = &recipes.own.timeline;
    timeline.playback = .playing;
    timeline.playhead = 35.5;
    try steps(10);
    try expectEqual(.playing, timeline.playback);
    try expect(timeline.playhead >= 12 and timeline.playhead < 14);
    try support.focus("recipe-seek", frame);
    try support.tap(.home, frame);
    try expectEqual(0, timeline.playhead);
    try expectEqual(.paused, timeline.playback);
    try support.click("recipe-loop", frame);
    try expect(!recipes.looping);
    timeline.playback = .playing;
    timeline.playhead = 59.8;
    try steps(10);
    try expectEqual(60, timeline.playhead);
    try expectEqual(.paused, timeline.playback);
}

test "the pad leaves a trail, and the options change what it shows" {
    var stage = try open(.recipes);
    defer stage.deinit();
    const own = &recipes.own;
    const before = own.point();
    try support.focus("recipe-xy", frame);
    try support.tap(.left, frame);
    try expect(own.point().x < before.x);
    try expectEqual(before, own.previous());
    for ([_][]const u8{ "recipe-trail", "recipe-pad-grid", "recipe-pad-solid", "recipe-content", "recipe-third" }) |tag| {
        try support.click(tag, frame);
    }
    const state = &recipes.position;
    try expect(state.overlay and state.plot and state.solid and !state.content and !state.third);
}

test "a message is sent, applied, and answered again" {
    var stage = try open(.recipes);
    defer stage.deinit();
    const message = &recipes.message;
    const full = message.revealed;
    try support.click("recipe-send", frame);
    try steps(1);
    try expectEqual(null, message.applied);
    try expect(!exists("recipe-send"));
    try steps(10);
    try expect(message.cursor > 0.5);
    // Whoever writes the next message does not change the one on its way.
    recipes.own.instruction[0] = 'X';
    try expectEqual('U', message.submitted.?[0]);
    try support.click("recipe-apply", frame);
    try expect(message.applied.? > 0.5);
    try expect(message.revealed < full);
    try steps(60);
    try expectEqual(full, message.revealed);
}

test "large text takes the whole width" {
    var stage = try open(.recipes);
    defer stage.deinit();
    const compact = try support.sizeOf("recipe-chat");
    try support.click("recipe-large", frame);
    try steps(3);
    const large = try support.sizeOf("recipe-chat");
    try expect(large.w > compact.w * 2);
}

test "the slot, the wheel and the pins agree" {
    var stage = try open(.recipes);
    defer stage.deinit();
    const state = &recipes.instrument;
    try std.testing.expectEqualStrings("expand", state.direction);
    const slot = try support.sizeOf("instrument-slot");
    try clickAt("instrument-slot", slot.w - 8, slot.h / 2);
    try expect(!std.mem.eql(u8, "expand", state.direction));
    const pins = state.pins;
    try support.click("instrument-pin", frame);
    var changed: usize = 0;
    for (pins, state.pins) |old, new| changed += @intFromBool(old != new);
    try expectEqual(1, changed);
    for ([_][]const u8{ "instrument-tags", "instrument-sweep", "instrument-panel" }) |tag| try support.click(tag, frame);
    try expect(!state.labels and !state.scanning and state.panel);
}

test "the recipes open the board, at the size of the original" {
    var stage = try open(.recipes);
    defer stage.deinit();
    try support.click("instrument-board", frame);
    try expectEqual(.instrument, Scene.app.view);
    try steps(4);
    try expectEqual(dvui.Size{ .w = 1248, .h = 1203 }, try support.sizeOf("board"));
}

test "a narrow page puts sections and panels below each other" {
    var stage = try support.openAt(.{ .w = 390, .h = 900 });
    defer stage.deinit();
    gallery.init();
    for ([_]gallery.View{ .recipes, .instrument, .parallax }) |view| {
        Scene.app = .{ .view = view };
        try steps(6);
    }
    Scene.app = .{ .view = .instrument };
    try steps(6);
    try expect((try support.sizeOf("board")).w <= 390 - 24);
}

test "the layers of the live strip move apart, and hold still for a drag" {
    var stage = try open(.parallax);
    defer stage.deinit();
    const gain = try corner("parallax-gain");
    const monitor = try corner("parallax-monitor");
    // The tag includes the margin, and the field starts after it.
    const field = try support.sizeOf("parallax-live");
    try support.moveTo("parallax-live", field.w - 18, 22);
    try steps(4);
    const near = (try corner("parallax-gain")).diff(gain);
    try expect(near.x != 0);
    try expect(near.x != (try corner("parallax-monitor")).diff(monitor).x);

    const track = try support.sizeOf("parallax-gain");
    try support.moveTo("parallax-gain", track.w * 0.7, 10);
    try steps(2);
    try support.press();
    try steps(1);
    const held = try corner("parallax-gain");
    try support.moveTo("parallax-gain", track.w * 0.85, 10);
    try steps(3);
    try expectEqual(held, try corner("parallax-gain"));
    try expect(parallax.level.gain > 80);
    try support.release();
    try steps(1);
    try support.click("parallax-monitor", frame);
    try expect(!parallax.monitor);

    _ = try dvui.currentWindow().addEventMouseMotion(.{ .pt = .{ .x = -10, .y = -10 } });
    try steps(4);
    try expectEqual(gain, try corner("parallax-gain"));
}

fn corner(tag: []const u8) !dvui.Point.Physical {
    return (try dvui.testing.tagGet(tag)).rect.topLeft();
}

test "the settings of the parallax page" {
    var stage = try open(.parallax);
    defer stage.deinit();
    const gain = try corner("parallax-gain");
    parallax.source = .manual;
    try steps(3);
    try expect(!std.meta.eql(gain, try corner("parallax-gain")));
    try support.click("parallax-motion", frame);
    try steps(3);
    try expectEqual(gain, try corner("parallax-gain"));

    parallax.view = .live;
    parallax.source = .pad;
    parallax.motion = true;
    try steps(3);
    try expect(!exists("parallax-still") and !exists("parallax-decor") and exists("parallax-live"));
    const rest = try corner("parallax-gain");
    try support.focus("parallax-pad", frame);
    try support.tap(.end, frame);
    try steps(3);
    try expect(parallax.pad.x != 0 or parallax.pad.y != 0);
    try expect(!std.meta.eql(rest, try corner("parallax-gain")));
}

test "reduced motion stops the sweep and the layers" {
    var stage = try open(.parallax);
    defer stage.deinit();
    const before = dvui.reduce_motion;
    defer dvui.reduce_motion = before;
    dvui.reduce_motion = true;
    const gain = try corner("parallax-gain");
    // The tag includes the margin, and the field starts after it.
    const field = try support.sizeOf("parallax-live");
    try support.moveTo("parallax-live", field.w - 18, 22);
    try steps(4);
    try expectEqual(gain, try corner("parallax-gain"));
    // Without motion the recipes come to rest.
    Scene.app.view = .recipes;
    try support.settle(frame);
}

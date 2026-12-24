//! The three consoles: what their controls do to the simulations behind them.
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
const consoles = &Scene.app.views.consoles;

/// A window that shows all three.
fn open(width: f32, height: f32) !dvui.testing {
    const stage = try support.openAt(.{ .w = width, .h = height });
    gallery.init();
    Scene.app = .{ .view = .consoles };
    try steps(4);
    return stage;
}

fn steps(count: usize) !void {
    for (0..count) |_| _ = try support.step(frame);
}

fn clickAt(tag: []const u8, x: f32, y: f32) !void {
    try support.moveTo(tag, x, y);
    try dvui.testing.click(.left);
    try steps(1);
}

test "the receiver hears less without gain" {
    var stage = try open(1300, 2300);
    defer stage.deinit();
    const state = &consoles.intercept;
    const before = state.history[state.history.len - 1];
    try support.focus("intercept-gain", frame);
    try support.tap(.home, frame);
    try expectEqual(0, state.gain);
    try steps(2);
    try expect(state.history[state.history.len - 1] < before);
}

test "the command line tunes and changes the mode" {
    var stage = try open(1300, 2300);
    defer stage.deinit();
    const state = &consoles.intercept;
    const before = state.coarse;
    try support.focus("intercept-command", frame);
    try dvui.testing.writeText("435.05");
    try steps(1);
    // The shortcuts of the console leave the letters of a command alone.
    try support.tap(.enter, frame);
    try expect(state.coarse > before);
    try dvui.testing.writeText("SSB");
    try steps(1);
    try support.tap(.enter, frame);
    try expectEqual(.SSB, state.mode);
}

test "a lock holds the tuning, and capturing stops and starts" {
    var stage = try open(1300, 2300);
    defer stage.deinit();
    const state = &consoles.intercept;
    try support.click("intercept-lock", frame);
    try expect(state.lock);
    const tuned = state.coarse;
    try support.focus("intercept-coarse", frame);
    try support.tap(.home, frame);
    try expectEqual(tuned, state.coarse);

    try support.click("intercept-capture", frame);
    try expect(!state.capturing);
    try support.focus("console-intercept", frame);
    try support.tap(.q, frame);
    try expect(state.capturing);
    // The other consoles do not listen, and neither does this one once the focus is elsewhere.
    try support.focus("console-traffic", frame);
    try support.tap(.q, frame);
    try expect(state.capturing);
}

test "a target on the radar takes the clearance" {
    var stage = try open(1300, 2300);
    defer stage.deinit();
    const state = &consoles.traffic;
    dvui.reduce_motion = true;
    defer dvui.reduce_motion = false;
    try clickAt("traffic-radar", 291, 64);
    try std.testing.expectEqualStrings("KR07", state.current().id);
    try support.click("traffic-issue", frame);
    try std.testing.expectEqualStrings("KR07 CLB FL320", state.messages.last().?.text.text());
    // The strips are the same selection.
    try clickAt("traffic-strips", 40, 56);
    try std.testing.expectEqualStrings("VL22", state.current().id);
}

test "the cursor, the vector and the next target" {
    var stage = try open(1300, 2300);
    defer stage.deinit();
    const state = &consoles.traffic;
    try support.focus("traffic-cursor", frame);
    try support.tap(.end, frame);
    try expectEqual(64, state.cursor.x);
    try support.click("traffic-vector", frame);
    try expect(state.vector);
    try support.focus("console-traffic", frame);
    try support.tap(.a, frame);
    try std.testing.expectEqualStrings("KR07", state.current().id);
}

test "steps, bypass, recording and the transport" {
    var stage = try open(1300, 2300);
    defer stage.deinit();
    dvui.reduce_motion = true;
    defer dvui.reduce_motion = false;
    const state = &consoles.sequencer;
    state.position = 0;
    const bass = 3;
    try expect(!state.pattern[bass][1]);
    try clickAt("sequencer-steps", 45, 105);
    try expect(state.pattern[bass][1]);
    try support.click("sequencer-bypass", frame);
    try expect(state.bypass);
    try support.click("sequencer-rec", frame);
    try expect(state.rec);
    try expect(state.pattern[0][0]);
    try support.focus("console-sequencer", frame);
    try support.tap(.z, frame);
    try expect(!state.pattern[0][0]);
    // The transport's buttons, from the left: back, pause, stop and forward.
    try clickAt("sequencer-transport", 72, 13);
    try expectEqual(.paused, state.playback);
    try clickAt("sequencer-transport", 146, 13);
    try expectEqual(4, state.timing().step);
}

test "simulations run while they are in the window, and rest when motion is reduced" {
    var stage = try open(1300, 700);
    defer stage.deinit();
    try steps(10);
    try expect(consoles.intercept.t > 0.5);
    try expectEqual(0, consoles.sequencer.phase);
    dvui.reduce_motion = true;
    defer dvui.reduce_motion = false;
    const t = consoles.intercept.t;
    try support.settle(frame);
    try expectEqual(t, consoles.intercept.t);
}

test "panels stay inside their console at any width" {
    for ([_]f32{ 1300, 1100, 700, 420, 330 }) |width| {
        var stage = try open(width, 5200);
        defer stage.deinit();
        const s = dvui.windowNaturalScale();
        for ([_][]const u8{ "console-intercept", "console-traffic", "console-sequencer" }) |tag| {
            const console = (try dvui.testing.tagGet(tag)).rect;
            try expect(console.x >= 0 and console.x + console.w <= width * s);
        }
        for ([_][2][]const u8{
            .{ "console-intercept", "intercept-command" },
            .{ "console-intercept", "intercept-replay" },
            .{ "console-traffic", "traffic-radar" },
            .{ "console-traffic", "traffic-clearance" },
            .{ "console-sequencer", "sequencer-transport" },
            .{ "console-sequencer", "sequencer-rec" },
        }) |pair| {
            const console = (try dvui.testing.tagGet(pair[0])).rect;
            const inside = (try dvui.testing.tagGet(pair[1])).rect;
            errdefer std.debug.print("{s} at {d}\n", .{ pair[1], width });
            try expect(inside.x >= console.x and inside.x + inside.w <= console.x + console.w + s);
            try expect(inside.y >= console.y and inside.y + inside.h <= console.y + console.h + s);
        }
    }
}

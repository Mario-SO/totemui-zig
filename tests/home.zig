//! The first view: its panel, its spiral, its header and what rests when.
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
const home = &Scene.app.views.home;

fn open(width: f32, height: f32) !dvui.testing {
    const stage = try support.openAt(.{ .w = width, .h = height });
    gallery.init();
    Scene.app = .{};
    try steps(4);
    return stage;
}

/// The same with motion reduced, which leaves nothing to wait for.
fn openStill() !dvui.testing {
    dvui.reduce_motion = true;
    const stage = try open(1200, 720);
    try support.settle(frame);
    return stage;
}

fn close(stage: *dvui.testing) void {
    stage.deinit();
    dvui.reduce_motion = false;
}

fn steps(count: usize) !void {
    for (0..count) |_| _ = try support.step(frame);
}

fn clickAt(tag: []const u8, x: f32, y: f32) !void {
    try support.moveTo(tag, x, y);
    try dvui.testing.click(.left);
    try steps(1);
}

/// Everything on the panel that moves by itself.
const Motion = struct {
    playhead: f64,
    frame: f64,
    angle: f64,
    point: totemui.Point,

    fn now() Motion {
        return .{
            .playhead = home.timeline.playhead,
            .frame = home.frame,
            .angle = home.angle,
            .point = home.spiral.point(),
        };
    }

    fn expectMoving() !void {
        const before = now();
        try steps(7);
        const after = now();
        try expect(before.playhead != after.playhead);
        try expect(before.frame != after.frame);
        try expect(before.angle != after.angle);
        try expect(!std.meta.eql(before.point, after.point));
    }
};

test "the gallery opens on the panel, which rests while it is out of sight" {
    var stage = try open(1280, 720);
    defer stage.deinit();
    try expectEqual(.home, Scene.app.view);
    try Motion.expectMoving();

    _ = try stage.window.addEventMouseMotion(.{ .pt = .{ .x = 20, .y = 300 } });
    for (0..20) |_| {
        _ = try stage.window.addEventMouseWheel(-200, .vertical, null);
        try steps(1);
    }
    try expect(!(try dvui.testing.tagGet("home-field")).visible);
    const held: Motion = .now();
    try steps(10);
    try expectEqual(held, Motion.now());
    try expectEqual(.playing, home.timeline.playback);

    for (0..20) |_| {
        _ = try stage.window.addEventMouseWheel(200, .vertical, null);
        try steps(1);
    }
    try Motion.expectMoving();
}

test "with reduced motion it opens paused and lets the window sleep" {
    var stage = try openStill();
    defer close(&stage);
    try expectEqual(.paused, home.timeline.playback);
    const held: Motion = .now();
    try steps(5);
    try expectEqual(held, Motion.now());
    // Someone who asks for it still gets it.
    try support.focus("home-gain", frame);
    home.command(.play);
    try steps(5);
    try expect(home.timeline.playhead > held.playhead);
    try expectEqual(held.angle, home.angle);
}

test "the spiral waits for whoever takes the point" {
    var stage = try open(1200, 720);
    defer stage.deinit();
    try clickAt("home-position", 20, 40);
    const manual = home.spiral.point();
    try expect(manual.x < 0 and manual.y > 0);
    try steps(6);
    try expectEqual(manual, home.spiral.point());
    try support.focus("home-position", frame);
    try support.tap(.right, frame);
    try expectEqual(manual.x + 1, home.spiral.point().x);
    try support.focus("home-gain", frame);
    try steps(6);
    try expect(!std.meta.eql(manual, home.spiral.point()));
}

test "gain writes the history, and the output scales it" {
    var stage = try openStill();
    defer close(&stage);
    try support.focus("home-gain", frame);
    try support.tap(.right, frame);
    try expectEqual(71, home.level.gain);
    try expectEqual(71, home.level.samples[home.level.samples.len - 1]);
    try support.focus("home-output", frame);
    try support.tap(.home, frame);
    try expectEqual(0, home.history()[0]);
    // The panel keeps its state to itself.
    try expectEqual(70, Scene.app.shared.level.gain);
}

test "a bank keeps its own mix" {
    var stage = try openStill();
    defer close(&stage);
    try support.focus("home-channel-1", frame);
    try support.tap(.home, frame);
    try expectEqual(0, home.mix.get(.A)[0]);
    try support.focus("home-bank", frame);
    home.bank = .B;
    try steps(1);
    try support.focus("home-channel-2", frame);
    try support.tap(.end, frame);
    try expectEqual(100, home.mix.get(.B)[1]);
    try expectEqual(46, home.mix.get(.A)[1]);
}

test "the wheel, the slot and the pin agree" {
    var stage = try openStill();
    defer close(&stage);
    try support.focus("home-wheel", frame);
    try support.tap(.right, frame);
    try expectEqual(4, home.slot);
    try expect(!home.pins[3]);
    try support.click("home-pin", frame);
    try expect(home.pins[3]);
    // The end of the stepper is its plus.
    const slot = try support.sizeOf("home-slot");
    try clickAt("home-slot", slot.w - 18, slot.h / 2);
    try expectEqual(5, home.slot);
}

test "pads and keys write the step under the playhead" {
    var stage = try openStill();
    defer close(&stage);
    const before = home.events();
    try support.click("home-pad-J", frame);
    try std.testing.expectEqualStrings("KICK  −  24", home.last.text());
    try expectEqual(25, home.timeline.playhead);
    try support.tap(.k, frame);
    try std.testing.expectEqualStrings("CUE  +  25", home.last.text());
    try expectEqual(before, home.events());

    // In the note, the same letters are text.
    try support.focus("home-note", frame);
    try dvui.testing.writeText("jik");
    try support.tap(.j, frame);
    try expectEqual(before, home.events());
    try support.tap(.enter, frame);
    try std.testing.expectEqualStrings("jik", home.last.text());
    try expectEqualStringsZ("", &home.message);
}

fn expectEqualStringsZ(expected: []const u8, buffer: []const u8) !void {
    try std.testing.expectEqualStrings(expected, std.mem.sliceTo(buffer, 0));
}

test "the magnification doubles the panel, as far as the window allows" {
    var stage = try openStill();
    defer close(&stage);
    const base = try support.sizeOf("home-gain");
    try clickAt("home-magnification", 48, 13);
    try expect(home.twice);
    try support.settle(frame);
    const enlarged = try support.sizeOf("home-gain");
    try expectEqual(2 * base.w, enlarged.w);
    try expectEqual(2 * base.h, enlarged.h);
    const field = try support.sizeOf("home-field");
    try expect(field.w <= 1200);
}

test "every section fits the panel at every width" {
    dvui.reduce_motion = true;
    defer dvui.reduce_motion = false;
    for ([_]f32{ 320, 342, 390, 566, 768, 1280 }) |width| {
        var stage = try open(width, 900);
        defer stage.deinit();
        try support.settle(frame);
        const field = (try dvui.testing.tagGet("home-field")).rect;
        const s = dvui.windowNaturalScale();
        try expect(field.x >= 0 and field.x + field.w <= width * s);
        for ([_][]const u8{
            "home-gain",   "home-transport", "home-seek",  "home-loop",      "home-looping", "home-bank",
            "home-scan",   "home-position",  "home-wheel", "home-slot",      "home-pin",     "home-pad-K",
            "home-output", "home-note",      "home-set",   "home-channel-4",
        }) |tag| {
            const inside = (try dvui.testing.tagGet(tag)).rect;
            errdefer std.debug.print("{s} at {d}\n", .{ tag, width });
            try expect(inside.x >= field.x - s and inside.x + inside.w <= field.x + field.w + s);
            try expect(inside.y >= field.y - s and inside.y + inside.h <= field.y + field.h + s);
        }
    }
}

test "links lead to the other views, and the consoles below are the same as on their own page" {
    var stage = try openStill();
    defer close(&stage);
    Scene.app.views.consoles.intercept.gain = 12;
    for ([_][]const u8{ "home-link-CATALOG", "home-link-RECIPES", "home-link-TEMPLATES", "home-link-PARALLAX" }, [_]gallery.View{
        .catalog, .recipes, .templates, .parallax,
    }) |tag, view| {
        Scene.app.view = .home;
        try steps(2);
        try support.click(tag, frame);
        try expectEqual(view, Scene.app.view);
    }
    Scene.app.view = .consoles;
    try steps(2);
    try expectEqual(12, Scene.app.views.consoles.intercept.gain);
}

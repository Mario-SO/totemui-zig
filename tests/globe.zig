const std = @import("std");
const totemui = @import("totemui");
const support = @import("support.zig");

const dvui = totemui.dvui;
const globe = totemui.readouts.globe;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const Scene = struct {
    const blips = [_]globe.Blip{
        .{ .id = "mad", .tag = "MAD", .label = "Madrid", .place = .{ .lat = 40.4, .lon = -3.7 } },
        // Behind the globe.
        .{ .id = "akl", .place = .{ .lat = -36.9, .lon = 174.8 } },
    };
    const few: []const []const u8 = &.{ "BRA", "ESP", "JPN", "EGY", "SGP" };

    var props: globe.Props = .{};
    var region: ?[]const u8 = null;
    var selection: ?[]const u8 = null;
    var center: totemui.LatLon = .{ .lat = 0, .lon = 10 };
    var clock: totemui.Clock = .init(.fps15);
    var reading: ?globe.Reading = null;
    var pressed: usize = 0;

    fn frame() !dvui.App.Result {
        var shown = props;
        shown.regions = .{ .below = .plain(keep) };
        const page = totemui.kit.layout.column(@src(), .{}, .{ .expand = .both });
        defer page.deinit();
        totemui.globe(@src(), shown, .{ .tag = "globe" });
        return .ok;
    }

    fn keep(now: globe.Reading) void {
        reading = now;
    }

    fn drawOverlay(plot: globe.Plot) void {
        std.debug.assert(plot.project(.{ .lat = 20, .lon = 0 }) != null);
        if (totemui.button(@src(), .{ .action = "OVER" }, .{ .tag = "over" }).clicked != null) pressed += 1;
    }

    /// The plot is 26 pixels from the top and 31 from the left when there is a dial.
    fn start(shown: globe.Props) !dvui.testing {
        props = shown;
        region = null;
        selection = "mad";
        center = .{ .lat = 0, .lon = 10 };
        clock = .init(.fps15);
        pressed = 0;
        const stage = try support.open();
        try support.settle(Scene.frame);
        return stage;
    }

    const everything: globe.Props = .{
        .size = 256,
        .drag = true,
        .blips = &blips,
        .selection = &selection,
        .region_selection = &region,
        .countries = few,
        .routes = &.{.{ .from = .{ .blip = "mad" }, .to = .{ .place = .{ .lat = 0, .lon = 0 } } }},
        .om = .{ .dial = true, .tags = true, .coordinates = .on },
    };
};
const frame = Scene.frame;
const left = 31;
const top = 26;

/// A step takes a tenth of a second.
fn steps(count: usize) !void {
    for (0..count) |_| _ = try support.step(frame);
}

fn click(x: f32, y: f32) !void {
    try support.moveTo("globe", x, y);
    try dvui.testing.click(.left);
    try steps(1);
}

fn expectCenter(lat: f64, lon: f64) !void {
    const at = Scene.reading.?.center;
    try std.testing.expectApproxEqAbs(lat, at.lat, 1e-6);
    try std.testing.expectApproxEqAbs(lon, at.lon, 1e-6);
}

test "a click picks the country under it, and the globe turns to it" {
    var stage = try Scene.start(Scene.everything);
    defer stage.deinit();
    try expectCenter(20, 0);
    try click(left + 178, top + 108);
    try expectEqualStrings("EGY", Scene.region.?);
    try expectEqualStrings("Egypt", Scene.reading.?.region.?.label);
    try std.testing.expect(Scene.reading.?.center.lon < 29);
    try steps(20);
    try expectCenter(26.2 * 0.6, 29.4);
    // Then it rests, and so does the app.
    try support.settle(frame);
    try expectEqual(null, try support.step(frame));
    // Water, and what is beside the globe, pick nothing.
    try click(left + 4, top + 4);
    try expectEqualStrings("EGY", Scene.region.?);
}

test "the dial goes from west to east and by name" {
    var stage = try Scene.start(Scene.everything);
    defer stage.deinit();
    // Past the plot and the one blip in sight.
    for (0..3) |_| try support.tap(.tab, frame);
    // The first press takes the country at the top.
    try support.tap(.right, frame);
    try expectEqualStrings("ESP", Scene.region.?);
    try support.tap(.right, frame);
    try expectEqualStrings("EGY", Scene.region.?);
    try support.tap(.end, frame);
    try expectEqualStrings("JPN", Scene.region.?);
    try support.tap(.right, frame);
    try expectEqualStrings("BRA", Scene.region.?);
    try dvui.testing.writeText("s");
    try steps(1);
    try expectEqualStrings("ESP", Scene.region.?);
    try steps(10);
    try dvui.testing.writeText("s");
    try steps(1);
    try dvui.testing.writeText("p");
    try steps(1);
    try expectEqualStrings("ESP", Scene.region.?);
    for ([_]dvui.enums.Key{ .left, .left, .page_up }) |key| try support.tap(key, frame);
    try expectEqualStrings("JPN", Scene.region.?);
    try support.tap(.home, frame);
    try expectEqualStrings("BRA", Scene.region.?);
}

test "a code on the dial can be pressed, and hands over the keyboard" {
    var stage = try Scene.start(Scene.everything);
    defer stage.deinit();
    // Spain is at the top with nothing chosen, and Egypt is beside it.
    try click(left + 128, 12);
    try expectEqualStrings("ESP", Scene.region.?);
    try support.tap(.right, frame);
    try expectEqualStrings("EGY", Scene.region.?);
    try support.tap(.left, frame);
    try steps(20);
    const angle = std.math.degreesToRadians(24.0);
    try click(left + 128 + 141 * @sin(angle), 12 + 141 * (1 - @cos(angle)));
    try expectEqualStrings("EGY", Scene.region.?);
}

test "a drag turns and picks nothing" {
    var stage = try Scene.start(Scene.everything);
    defer stage.deinit();
    try support.moveTo("globe", left + 60, top + 200);
    try support.press();
    try steps(1);
    try support.moveTo("globe", left + 62, top + 200);
    try steps(1);
    try expectCenter(20, 0);
    try support.moveTo("globe", left + 117, top + 200);
    try steps(1);
    // Half a radius is half a radian.
    try expectCenter(20, -std.math.radiansToDegrees(0.5));
    try support.moveTo("globe", left + 60, top + 800);
    try steps(1);
    try expectCenter(80, 0);
    try support.release();
    try steps(1);
    try expectEqual(null, Scene.region);
    // The plot has the keyboard now.
    try support.tap(.down, frame);
    try support.tap(.right, frame);
    try expectCenter(75, 5);
}

test "blips are buttons, and one out of sight is not" {
    var stage = try Scene.start(Scene.everything);
    defer stage.deinit();
    Scene.selection = null;
    try click(left + 122, top + 88);
    try expectEqualStrings("mad", Scene.selection.?);
    try expectEqual(null, Scene.region);
}

test "an overlay ignores the pointer" {
    var props = Scene.everything;
    props.overlay = .plain(Scene.drawOverlay);
    var stage = try Scene.start(props);
    defer stage.deinit();
    try support.click("over", frame);
    try expectEqual(0, Scene.pressed);
}

test "the caller owns the center, and a new region takes it over" {
    var stage = try Scene.start(.{
        .size = 256,
        .drag = true,
        .center = &Scene.center,
        .region_selection = &Scene.region,
    });
    defer stage.deinit();
    try expectCenter(0, 10);
    try support.tap(.tab, frame);
    try support.tap(.right, frame);
    try expectEqual(totemui.LatLon{ .lat = 0, .lon = 15 }, Scene.center);
    // The dial does not show, and works from the keyboard.
    try support.tap(.tab, frame);
    try support.tap(.home, frame);
    try expectEqualStrings("WLF", Scene.region.?);
    try expectEqual(-178.1, Scene.center.lon);
    Scene.region = "EGY";
    try steps(20);
    try expectCenter(26.2 * 0.6, 29.4);
}

test "it keeps the region itself, until it is given another one" {
    var stage = try Scene.start(.{ .size = 256, .om = .{ .dial = true } });
    defer stage.deinit();
    try click(left + 178, top + 108);
    try expectEqualStrings("EGY", Scene.reading.?.region.?.id);
    Scene.props.region = "BRA";
    try steps(20);
    try expectEqualStrings("BRA", Scene.reading.?.region.?.id);
    try expectCenter(-12.1 * 0.6, -49.6);
}

test "it lands at once for reduced motion" {
    dvui.reduce_motion = true;
    defer dvui.reduce_motion = false;
    var stage = try Scene.start(Scene.everything);
    defer stage.deinit();
    try click(left + 178, top + 108);
    try expectCenter(26.2 * 0.6, 29.4);
}

test "it spins until a country is lit" {
    var stage = try Scene.start(.{ .size = 200, .height = 80, .spin = true, .clock = &Scene.clock });
    defer stage.deinit();
    try expectEqual(80, (try support.sizeOf("globe")).h);
    const before = Scene.reading.?.center.lon;
    try steps(10);
    // A turn takes sixteen seconds.
    try std.testing.expectApproxEqAbs(-22.5, Scene.reading.?.center.lon - before, 1.6);
    Scene.props.region = "BRA";
    try steps(20);
    try expectCenter(-12.1 * 0.6, -49.6);
}

test "a flat map has an axis, no dial, and turns only around" {
    var stage = try Scene.start(.{
        .projection = .flat,
        .size = 360,
        .drag = true,
        .region = "BRA",
        .om = .{ .axis = true, .dial = true },
    });
    defer stage.deinit();
    // The map, a gap and the axis.
    try expectEqual(dvui.Size{ .w = 360, .h = 140 + 6 + 13 }, try support.sizeOf("globe"));
    try support.tap(.tab, frame);
    try support.tap(.right, frame);
    try support.tap(.up, frame);
    try expectCenter(20, 5);
}

test "a globe that only shows leaves the pointer and the keyboard alone" {
    var stage = try Scene.start(.{ .size = 256, .blips = &Scene.blips, .selected = "mad", .om = .{ .tags = true } });
    defer stage.deinit();
    try click(122, 88);
    try support.tap(.tab, frame);
    try expectEqual(null, dvui.focusedWidgetId());
    try expectEqualStrings("mad", Scene.reading.?.selected.?);
}

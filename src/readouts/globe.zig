//! The world as a globe or a flat map, with marks, routes and a lit country.
//!
//! The globe turns to face the country that is lit. With `drag` it turns by the pointer and the arrow
//! keys. A click picks the country under it once there is a `region_selection` or a dial. The dial goes
//! from country to country by the arrow keys, Page Up, Page Down, Home, End, and the first letters of a
//! name.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const anchor = @import("../internal/anchor.zig");
const art = @import("../kit/art.zig");
const blip = @import("blip.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../kit/control.zig");
const countries = @import("../countries.zig");
const depth = @import("../parallax.zig");
const dials = @import("../internal/dial.zig");
const frames = @import("../internal/frame.zig");
const keys = @import("../internal/keys.zig");
const label = @import("label.zig");
const layout = @import("../kit/layout.zig");
const position = @import("../internal/position.zig");
const range = @import("../internal/range.zig");
const ring = @import("../internal/ring.zig");
const sphere = @import("../internal/sphere.zig");
const target = @import("../internal/target.zig");
const text = @import("../kit/text.zig");
const value = @import("value.zig");
const Clock = @import("../clock.zig").Clock;
const Painter = @import("../kit/pixels.zig").Painter;

const LatLon = types.LatLon;
const Pixel = position.Pixel;

pub const Country = countries.Country;
pub const Projection = sphere.Projection;

pub const Blip = struct {
    id: []const u8,
    place: LatLon,
    kind: blip.Kind = .diamond,
    tone: ?types.Tone = null,
    tag: ?[]const u8 = null,
    /// Accessible name. Null is the tag or the id.
    label: ?[]const u8 = null,

    fn name(shown: Blip) []const u8 {
        return shown.label orelse shown.tag orelse shown.id;
    }
};

/// An end of a route.
pub const Stop = union(enum) {
    /// The id of a blip. A route to one that is not there is not drawn.
    blip: []const u8,
    place: LatLon,
};

/// The shortest way between two places.
pub const Route = struct { from: Stop, to: Stop, tone: types.Tone = .green };

pub const Reading = struct {
    projection: Projection,
    /// The place in the middle of the plot right now, including while it turns.
    center: LatLon,
    blips: []const Blip,
    selected: ?[]const u8,
    /// The lit country.
    region: ?Country,
};

/// Places the content of an overlay with the same projection that the blips use.
pub const Plot = struct {
    view: sphere.View,

    pub fn width(plot: Plot) i32 {
        return plot.view.width;
    }

    pub fn height(plot: Plot) i32 {
        return plot.view.height;
    }

    /// Null for a place out of sight.
    pub fn project(plot: Plot, place: LatLon) ?Pixel {
        return plot.view.project(place);
    }
};

pub const Om = struct {
    /// Country codes around the rim, to turn through and pick from. A flat map has none.
    dial: bool = false,
    tags: bool = false,
    /// Dots behind the land, or meridians and parallels on a flat map.
    grid: bool = true,
    /// The mark on the lit country. It keeps small ones findable.
    pin: bool = true,
    /// Longitudes under a flat map.
    axis: bool = false,
    /// The position of the lit country, or of the center when there is none.
    coordinates: union(enum) { off, on, custom: types.Region(Reading) } = .off,
};

pub const Props = struct {
    /// What assistive technology calls it.
    label: []const u8 = "World",
    projection: Projection = .globe,
    blips: []const Blip = &.{},
    routes: []const Route = &.{},
    /// The id of the selected blip.
    selected: ?[]const u8 = null,
    /// Point this at your selection to make every blip a button. The globe writes ids of `blips`
    /// here, slices that must outlive the frame, and reads them from here instead of `selected`.
    selection: ?*?[]const u8 = null,
    /// The ISO 3166-1 alpha-3 code of the country to light. The globe turns to face it.
    region: ?[]const u8 = null,
    /// Point this at your region to let people pick a country. The globe writes codes here that last
    /// forever, and reads them from here instead of `region`.
    region_selection: ?*?[]const u8 = null,
    /// The codes of the countries on offer. Null is all of `totemui.countries`.
    countries: ?[]const []const u8 = null,
    /// The place to face, which the globe changes when it is turned. Null faces the lit country, and
    /// keeps the place that it is turned to.
    center: ?*LatLon = null,
    /// Turn it by the pointer or the arrow keys.
    drag: bool = false,
    /// Turn slowly until a country is lit.
    spin: bool = false,
    /// Moves it. Null is a clock of its own at 15 fps.
    clock: ?*Clock = null,
    /// Width of the plot in whole pixels. The globe is square, and the flat map is wider than tall.
    size: f64 = position.plot_size,
    /// Cut the plot off below this many pixels, to show a globe as a horizon.
    height: ?f64 = null,
    /// Side of a cell of land, including the gap of 1. Null is 3, or 4 from a size of 320.
    cell: ?f64 = null,
    /// Color of the lit country.
    tone: types.Face = .pink,
    /// Draw over the world and under the blips, in plot pixels. It ignores the pointer.
    overlay: ?types.Region(Plot) = null,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

/// What a globe faces when nothing says otherwise.
const home: LatLon = .{ .lat = 20, .lon = 0 };

/// A move of more degrees than this turns. Smaller ones, such as a center driven by a clock, land at
/// once.
const far = 6;

/// Degrees in a millisecond, for a turn of sixteen seconds.
const spin_rate = 0.0225;

/// How far the pointer moves before a press becomes a drag.
const slop = 4;

/// Where the globe is on its way to what it faces.
const Heading = struct {
    target: LatLon,
    view: LatLon,
    turning: bool = false,

    fn face(heading: *Heading, to: LatLon, turns: bool) void {
        if (std.meta.eql(heading.target, to)) return;
        heading.target = to;
        heading.turning = turns and sphere.distance(heading.view, to) > far;
        if (!heading.turning) heading.view = to;
    }

    fn advance(heading: *Heading, ms: f64) void {
        if (heading.turning) {
            if (ms > 0) heading.view = sphere.ease(heading.view, heading.target, ms);
            heading.turning = !std.meta.eql(heading.view, heading.target);
        } else heading.view.lon = sphere.wrap(heading.view.lon - ms * spin_rate);
    }
};

/// A press on the plot, which may become a drag.
const Press = struct { x: f64, y: f64, from: LatLon, moved: bool = false };

const State = struct {
    clock: Clock,
    heading: Heading,
    /// The lit country when the globe keeps it itself, and the prop as it was. Indices of countries.
    own: ?usize,
    given: ?usize,
    /// The lit country of the previous frame.
    seen: ?usize,
    /// Where it was turned to. Without a `center`, it stays there.
    held: ?LatLon = null,
    press: ?Press = null,
    search: dials.Search = .{},
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    check(props);
    const arena = dvui.currentWindow().arena();
    const flat = props.projection == .flat;
    const width = contract.check("globe", range.pixels(props.size, 64));
    const full: u31 = if (flat)
        @intFromFloat(range.round(@as(f64, @floatFromInt(width)) * sphere.flat_span / 360))
    else
        width;
    const height = if (props.height) |most| @min(full, contract.check("globe", range.pixels(most, 24))) else full;
    const dialed = props.om.dial and !flat;
    const picks = props.region_selection != null or dialed;

    const available = dvui.parentGet().data().contentRect().w;
    const given = lookUp(props.region);
    const state = dvui.dataGetPtr(null, frames.idOf(src, opts), "_globe", State) orelse new: {
        const lit = if (props.region_selection) |region| lookUp(region.*) else given;
        const at = facing(props, null, lit);
        dvui.dataSet(null, frames.idOf(src, opts), "_globe", State{
            .clock = .init(.fps15),
            .heading = .{ .target = at, .view = at },
            .own = given,
            .given = given,
            .seen = lit,
        });
        break :new dvui.dataGetPtr(null, frames.idOf(src, opts), "_globe", State).?;
    };
    if (state.given != given) {
        state.given = given;
        state.own = given;
    }
    var globe: Globe = .{
        .props = props,
        .state = state,
        .offered = offer(arena, props),
        .view = .{ .projection = props.projection, .width = width, .height = height, .center = home },
    };

    var frame: frames.Frame(Reading) = .init(src, "Globe", props.regions, globe.read(), opts);
    defer frame.deinit();
    const column = layout.column(@src(), .{ .gap = 6 }, .{});
    defer column.deinit();

    {
        // The dial reaches past the plot by this much.
        const radius = sphere.radiusOf(width);
        const wide: f32 = @floatFromInt(width);
        const past = struct {
            fn by(distance: i32, side: f32) f32 {
                return @max(0, @as(f32, @floatFromInt(distance)) - side / 2);
            }
        };
        const above = if (dialed) past.by(radius + 40, wide) else 0;
        const beside = if (dialed) past.by(radius + 45, wide) else 0;
        const size: dvui.Size = .{ .w = wide + 2 * beside, .h = @as(f32, @floatFromInt(height)) + above };
        const acts = props.selection != null or props.drag or picks;
        const stage = layout.row(@src(), .{}, .{
            .name = "Globe plot",
            .role = if (acts) .group else .image,
            .label = .{ .text = describe(arena, props.label, globe.read()) },
            .min_size_content = size,
            .max_size_content = .{ .w = size.w, .h = size.h },
        });
        defer stage.deinit();
        globe.drawStage(&stage.wd, .{ .x = beside, .y = above, .w = wide, .h = @floatFromInt(height) }, .{
            .radius = radius,
            .x = beside + wide / 2,
            .y = above + wide / 2,
            .size = size,
        }, dialed, picks);
    }
    const reading = globe.read();
    frame.reading = reading;
    if (flat and props.om.axis) drawAxis(@src(), globe.view);
    switch (props.om.coordinates) {
        .off => {},
        .on => drawCoordinates(@src(), reading, available),
        .custom => |region| region.draw(reading),
    }
}

const Globe = struct {
    props: Props,
    state: *State,
    /// Indices of the countries to pick from.
    offered: []const usize,
    /// The plot. Its center is up to date once the events are handled.
    view: sphere.View,

    fn region(globe: *const Globe) ?usize {
        return if (globe.props.region_selection) |chosen| lookUp(chosen.*) else globe.state.own;
    }

    fn pick(globe: *Globe, country: usize) void {
        if (globe.props.region_selection) |chosen| {
            chosen.* = countries.all[country].id;
        } else globe.state.own = country;
    }

    fn turn(globe: *Globe, next: LatLon) void {
        if (globe.props.center) |center| center.* = next else globe.state.held = next;
    }

    /// Turn by some degrees. A flat map only turns around.
    fn turnBy(globe: *Globe, from: LatLon, lat: f64, lon: f64) void {
        globe.turn(.{
            .lat = if (globe.props.projection == .flat) from.lat else std.math.clamp(from.lat + lat, -80, 80),
            .lon = sphere.wrap(from.lon + lon),
        });
    }

    fn read(globe: *const Globe) Reading {
        const props = globe.props;
        return .{
            .projection = props.projection,
            .center = globe.state.heading.view,
            .blips = props.blips,
            .selected = if (props.selection) |selection| selection.* else props.selected,
            .region = if (globe.region()) |index| countries.all[index] else null,
        };
    }

    fn top(globe: *const Globe) dials.Top {
        if (globe.region()) |lit| {
            if (std.mem.findScalar(usize, globe.offered, lit)) |index| return .{ .index = index, .chosen = true };
        }
        return .{ .index = nearest(globe.offered, globe.state.heading.view.lon), .chosen = false };
    }

    /// Aim the plot at where the globe is. A flat map has the equator in the middle.
    fn aim(globe: *Globe) void {
        const at = globe.state.heading.view;
        globe.view.center = .{ .lat = if (globe.props.projection == .flat) 0 else at.lat, .lon = at.lon };
    }

    /// Everything on the stage. `area` is the plot. The parts are made in the order of the keyboard,
    /// and get their events from the front to the back.
    fn drawStage(
        globe: *Globe,
        wd: *dvui.WidgetData,
        area: dvui.Rect,
        shape: dials.Shape,
        dialed: bool,
        picks: bool,
    ) void {
        const props = globe.props;
        const state = globe.state;
        const arena = dvui.currentWindow().arena();
        const rs = wd.contentRectScale();
        const plot_rs = rs.rectToRectScale(area);
        var painter: Painter = .init(plot_rs);
        const inside = painter.physical(0, 0, area.w, area.h);

        globe.aim();
        var surface: ?controls.Control = null;
        if (props.drag or picks) {
            const turner: dvui.Options = .{
                .role = .slider,
                .label = .{ .text = arena.print("{s} position", .{props.label}) catch props.label },
            };
            const covering: dvui.Options = .{ .role = .none, .tab_index = 0 };
            surface = @as(controls.Control, undefined);
            surface.?.init(
                @src(),
                .{ .size = .{}, .keys = .{ .activate = false, .travel = props.drag } },
                (dvui.Options{ .name = "Globe surface", .rect = area }).override(if (props.drag) turner else covering),
            );
        }
        defer if (surface) |*control| control.deinit();
        const plot: target.Plot = .{ .x = area.x, .y = area.y, .width = globe.view.width, .height = globe.view.height };
        const targets = globe.place(arena);
        const buttons: []controls.Control = if (props.selection != null) target.open(arena, targets, plot) else &.{};
        defer for (buttons) |*button| button.deinit();
        var dial: dials.Dial = .{ .offered = globe.offered, .shape = shape, .show = dialed };
        if (picks) dial.open(@src(), arena.print("{s} region", .{props.label}) catch props.label);
        defer if (picks) dial.control.deinit();

        if (picks) if (dial.next(globe.top(), &state.search)) |index| globe.pick(globe.offered[index]);
        {
            const clip = dvui.clip(inside);
            defer dvui.clipSet(clip);
            if (props.selection) |selection| target.click(targets, buttons, selection);
            if (surface) |*control| globe.handle(control, picks);
        }
        globe.move(wd);
        globe.aim();
        if (picks) dial.describe(globe.top());
        if (surface) |*control| if (props.drag) {
            const at = state.heading.view;
            access.valueText(&control.wd, print(arena, at));
            access.range(&control.wd, .{ .value = range.round(at.lon), .min = -180, .max = 180 });
        };

        {
            const clip = dvui.clip(inside);
            defer dvui.clipSet(clip);
            globe.drawWorld(&painter);
            if (surface) |*control| if (control.ring()) {
                painter.border(0, 0, area.w, area.h, 1, theme.tone(.blue));
            };
            if (props.om.pin) if (globe.region()) |lit| {
                if (globe.view.project(countries.all[lit].place)) |at| drawPin(&painter, at);
            };
            painter.finish();
            if (props.overlay) |overlay| {
                // Everything on the plot touches its neighbors.
                var tight = theme.current().*;
                tight.gap = 0;
                const outer = theme.set(tight);
                defer _ = theme.set(outer);
                // A layer of a parallax field ignores the pointer, and one that is disabled never moves.
                const field = depth.parallax(@src(), .{ .clock = &state.clock, .disabled = true }, .{ .rect = area });
                defer field.deinit();
                const layer = depth.layer(@src(), .{}, .{ .rect = .{ .w = area.w, .h = area.h } });
                defer layer.deinit();
                overlay.draw(.{ .view = globe.view });
            }
            const selected = globe.read().selected;
            // The globe may have turned since the buttons were made, so the marks are placed again. Both
            // lists name the same blips, as long as none of them went over the rim.
            for (globe.place(arena)) |shown| {
                const button = for (buttons, targets[0..buttons.len]) |*button, old| {
                    if (std.mem.eql(u8, old.id, shown.id)) break button;
                } else null;
                target.draw(plot_rs, shown, plot, selected, button);
            }
        }
        if (picks) dial.draw(rs, globe.top());
    }

    /// The blips in sight.
    fn place(globe: *const Globe, arena: std.mem.Allocator) []const target.Target {
        const props = globe.props;
        const targets = arena.alloc(target.Target, props.blips.len) catch return &.{};
        var count: usize = 0;
        for (props.blips) |shown| {
            targets[count] = .{
                .id = shown.id,
                .name = shown.name(),
                .kind = shown.kind,
                .tone = shown.tone,
                .tag = if (props.om.tags) shown.tag orelse "" else "",
                .at = globe.view.project(shown.place) orelse continue,
            };
            count += 1;
        }
        return targets[0..count];
    }

    /// Turn and pick on the plot itself.
    fn handle(globe: *Globe, control: *controls.Control, picks: bool) void {
        const state = globe.state;
        while (control.next()) |input| switch (input) {
            .press => |pointer| state.press = .{ .x = pointer.x, .y = pointer.y, .from = state.heading.view },
            .drag => |pointer| if (state.press) |*start| {
                const dx = pointer.x - start.x;
                const dy = pointer.y - start.y;
                if (!start.moved and std.math.hypot(dx, dy) < slop) continue;
                start.moved = true;
                if (!globe.props.drag) continue;
                const width: f64 = @floatFromInt(globe.view.width);
                const radius: f64 = @floatFromInt(sphere.radiusOf(globe.view.width));
                const rate = if (globe.props.projection == .flat) 360 / width else std.math.deg_per_rad / radius;
                globe.turnBy(start.from, dy * rate, -dx * rate);
            },
            .release => |pointer| {
                const start = state.press orelse continue;
                state.press = null;
                if (start.moved or !picks) continue;
                globe.aim();
                const spot = globe.view.unproject(.{ .x = pointer.x, .y = pointer.y }) orelse continue;
                const country = sphere.countryAt(spot.place) orelse continue;
                if (std.mem.findScalar(usize, globe.offered, country) != null) globe.pick(country);
            },
            .cancel => state.press = null,
            .key => |key| if (globe.props.drag and keys.plain(key)) {
                const lat: f64, const lon: f64 = switch (key.code) {
                    .left => .{ 0, -5 },
                    .right => .{ 0, 5 },
                    .up => .{ 5, 0 },
                    .down => .{ -5, 0 },
                    else => continue,
                };
                control.consume();
                globe.turnBy(state.heading.view, lat, lon);
                globe.follow();
            },
            else => {},
        };
        // Only a globe that turns takes the keyboard.
        if (!globe.props.drag and control.focused()) dvui.focusWidget(null, null, null);
    }

    /// Whether anything may move by itself now.
    fn moves(globe: *const Globe) bool {
        return globe.state.press == null and !dvui.reduce_motion;
    }

    fn follow(globe: *Globe) void {
        const to = facing(globe.props, globe.state.held, globe.region());
        globe.state.heading.face(to, globe.moves());
    }

    /// Go on toward what the globe faces.
    fn move(globe: *Globe, wd: *const dvui.WidgetData) void {
        const state = globe.state;
        const lit = globe.region();
        // A new region takes over from wherever the globe was turned to.
        if (state.seen != lit) {
            state.seen = lit;
            if (globe.props.projection == .globe) if (lit) |country| globe.turn(front(country));
        }
        globe.follow();
        const spins = globe.props.spin and lit == null and globe.moves();
        // Off the screen it rests, and so does the app.
        if (!(state.heading.turning or spins) or !wd.visible()) return;
        const clock = globe.props.clock orelse &state.clock;
        state.heading.advance(clock.tick(.motion));
    }

    fn drawWorld(globe: *const Globe, painter: *Painter) void {
        const view = globe.view;
        const line = theme.current().line;
        if (view.projection == .globe) {
            const radius = sphere.radiusOf(view.width);
            const middle = @as(f32, @floatFromInt(view.width)) / 2;
            if (globe.props.om.grid) drawSea(painter, view, globe.cell(), middle, @floatFromInt(radius - 2));
            // The outer edge of the ring is on the radius.
            ring.draw(painter, middle, middle, @as(f32, @floatFromInt(radius)) - 0.5, line);
        } else if (globe.props.om.grid) {
            var meridians: Meridians = .{ .view = view };
            while (meridians.next()) |at| {
                var y: i32 = 0;
                while (y < view.height) : (y += 4) painter.rect(at.x, y, 1, 1, line);
            }
            for ([_]f64{ 60, 30, 0, -30 }) |lat| {
                const at = view.project(.{ .lat = lat, .lon = view.center.lon }) orelse continue;
                painter.dots(0, at.y, view.width, 4, line);
            }
        }
        const side = globe.cell();
        const muted = theme.tone(.muted);
        const lit = theme.tone(globe.props.tone.tone());
        var land = view.land(side, globe.region());
        while (land.next()) |at| {
            const color = switch (at.ink) {
                .land => muted,
                .rim => if (@mod(at.column + at.row, 2) == 0) muted else continue,
                .region => lit,
            };
            painter.rect(at.column * side, at.row * side, side - 1, side - 1, color);
        }
        for (globe.props.routes) |shown| {
            const from = globe.stop(shown.from) orelse continue;
            const to = globe.stop(shown.to) orelse continue;
            const color = theme.tone(shown.tone);
            var route = view.route(from, to);
            while (route.next()) |points| {
                var path: position.PathIterator = .{ .points = points };
                while (path.next()) |dot| if (dot.step % 4 < 2) painter.rect(dot.x, dot.y, 1, 1, color);
            }
        }
    }

    fn cell(globe: *const Globe) i32 {
        if (globe.props.cell) |side| return contract.check("globe", range.pixels(side, 2));
        return if (globe.view.width < 320) 3 else 4;
    }

    fn stop(globe: *const Globe, end: Stop) ?LatLon {
        return switch (end) {
            .place => |at| at,
            .blip => |id| for (globe.props.blips) |shown| {
                if (std.mem.eql(u8, shown.id, id)) break shown.place;
            } else null,
        };
    }
};

fn check(props: Props) void {
    const finite = struct {
        fn place(at: LatLon) bool {
            return std.math.isFinite(at.lat) and std.math.isFinite(at.lon);
        }

        fn stop(end: Stop) bool {
            return switch (end) {
                .blip => true,
                .place => |at| place(at),
            };
        }
    };
    var ok = if (props.center) |center| finite.place(center.*) else true;
    for (props.blips) |shown| ok = ok and finite.place(shown.place);
    for (props.routes) |route| ok = ok and finite.stop(route.from) and finite.stop(route.to);
    contract.require("globe", ok, "expected finite coordinates");
}

fn lookUp(id: ?[]const u8) ?usize {
    return sphere.find(id orelse return null);
}

/// The indices of the countries on offer, from west to east.
fn offer(arena: std.mem.Allocator, props: Props) []const usize {
    const all = arena.alloc(usize, countries.all.len) catch return &.{};
    var count: usize = 0;
    for (countries.all, 0..) |country, i| {
        const offered = if (props.countries) |ids| for (ids) |id| {
            if (std.mem.eql(u8, id, country.id)) break true;
        } else false else true;
        if (!offered) continue;
        all[count] = i;
        count += 1;
    }
    return all[0..count];
}

/// What the globe should face.
fn facing(props: Props, held: ?LatLon, region: ?usize) LatLon {
    if (props.center) |center| return center.*;
    if (held) |place| return place;
    if (props.projection == .globe) if (region) |country| return front(country);
    return home;
}

/// Face a country from nearer the equator, so that north stays up and the poles stay at the edge.
fn front(country: usize) LatLon {
    const place = countries.all[country].place;
    return .{ .lat = place.lat * 0.6, .lon = place.lon };
}

/// The country whose longitude is nearest, for a dial with nothing chosen.
fn nearest(offered: []const usize, lon: f64) usize {
    var best: usize = 0;
    var least = std.math.inf(f64);
    for (offered, 0..) |country, i| {
        const away = @abs(sphere.wrap(countries.all[country].place.lon - lon));
        if (away >= least) continue;
        least = away;
        best = i;
    }
    return best;
}

/// The meridians of a flat map, and where they are on it.
const Meridians = struct {
    view: sphere.View,
    lon: i32 = -180,

    const Meridian = struct { lon: i32, x: i32 };

    fn next(meridians: *Meridians) ?Meridian {
        while (meridians.lon < 180) {
            const lon = meridians.lon;
            meridians.lon += if (meridians.view.width < 480) 60 else 30;
            const at = meridians.view.project(.{ .lat = 0, .lon = @floatFromInt(lon) }) orelse continue;
            return .{ .lon = lon, .x = at.x };
        }
        return null;
    }
};

/// A dot at every fourth cell of the disk.
fn drawSea(painter: *Painter, view: sphere.View, cell: i32, middle: f32, radius: f32) void {
    var y: i32 = 0;
    while (y < view.height) : (y += 4 * cell) {
        var x: i32 = 0;
        while (x < view.width) : (x += 4 * cell) {
            const dx = @as(f32, @floatFromInt(x)) + 0.5 - middle;
            const dy = @as(f32, @floatFromInt(y)) + 0.5 - middle;
            if (std.math.hypot(dx, dy) <= radius) painter.rect(x, y, 1, 1, theme.current().line);
        }
    }
}

/// Mark a place with the four corners of a grip around a dot.
fn drawPin(painter: *Painter, at: Pixel) void {
    const x: f32 = @floatFromInt(at.x);
    const y: f32 = @floatFromInt(at.y);
    const paper = theme.tone(.paper);
    painter.art(art.grip, anchor.start(x + 0.5, 12), anchor.start(y + 0.5, 12), paper);
    painter.rect(x - 2, y - 2, 5, 5, theme.current().ink);
    painter.rect(x - 1, y - 1, 3, 3, paper);
}

/// The longitudes under a flat map. One at the very edge would be cut in half.
fn drawAxis(src: std.lang.SourceLocation, view: sphere.View) void {
    const arena = dvui.currentWindow().arena();
    var wd: dvui.WidgetData = .init(src, .{}, .{
        .name = "Globe axis",
        .role = .none,
        .min_size_content = .{ .w = @floatFromInt(view.width), .h = 13 },
    });
    wd.register();
    var meridians: Meridians = .{ .view = view };
    while (meridians.next()) |at| {
        if (at.x <= 16 or at.x >= view.width - 16) continue;
        const side = if (at.lon == -180 or at.lon == 0) "" else if (at.lon < 0) "W" else "E";
        const string = arena.print("{d:0>3}{s}", .{ @abs(at.lon), side }) catch continue;
        const x = @as(f32, @floatFromInt(at.x)) - text.body.width(string) / 2;
        text.paint(wd.contentRectScale(), string, x, 0, .{ .color = theme.tone(.muted) });
    }
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

const Axis = enum { lat, lon };

/// A latitude or a longitude in print.
fn coordinate(arena: std.mem.Allocator, degrees: f64, axis: Axis) []const u8 {
    const side: u8 = switch (axis) {
        .lat => if (degrees < 0) 'S' else 'N',
        .lon => if (degrees < 0) 'W' else 'E',
    };
    // Halves round up, as in the original.
    const tenths: u32 = @intFromFloat(range.round(@abs(degrees) * 10));
    return arena.print("{d:0>2}.{d}{c}", .{ tenths / 10, tenths % 10, side }) catch "";
}

fn print(arena: std.mem.Allocator, place: LatLon) []const u8 {
    return arena.print("{s} {s}", .{ coordinate(arena, place.lat, .lat), coordinate(arena, place.lon, .lon) }) catch "";
}

fn drawCoordinates(src: std.lang.SourceLocation, reading: Reading, available: f32) void {
    const arena = dvui.currentWindow().arena();
    const place = if (reading.region) |country| country.place else reading.center;
    const Pair = struct { name: []const u8, value: []const u8, treatment: value.Treatment };
    var pairs: [3]Pair = undefined;
    var count: usize = 0;
    if (reading.region) |country| {
        pairs[count] = .{ .name = "REGION", .value = country.id, .treatment = .inverse };
        count += 1;
    }
    pairs[count] = .{ .name = "LAT", .value = coordinate(arena, place.lat, .lat), .treatment = .accent };
    pairs[count + 1] = .{ .name = "LON", .value = coordinate(arena, place.lon, .lon), .treatment = .accent };
    count += 2;

    // It wraps where the parent of the globe ends, which may be wider than the plot.
    const gap = 16;
    var width: f32 = -gap;
    for (pairs[0..count]) |pair| {
        width += gap + text.body.width(pair.name) + 4 + text.body.width(pair.value) + 4;
    }
    const row = layout.row(src, .{ .gap = gap, .line_gap = 4, .wrap = true }, .{
        .min_size_content = .{ .w = @max(0, @min(width, available)) },
    });
    defer row.deinit();
    for (pairs[0..count], 0..) |pair, i| {
        const both = layout.row(@src(), .{ .gap = 4, .cross = .center }, .{ .id_extra = i });
        defer both.deinit();
        label.draw(@src(), .{ .text = pair.name, .tone = .muted }, .{});
        value.draw(@src(), .{ .value = .{ .text = pair.value }, .treatment = pair.treatment }, .{});
    }
}

fn describe(arena: std.mem.Allocator, name: []const u8, reading: Reading) []const u8 {
    var words: std.ArrayList(u8) = .empty;
    if (name.len > 0) words.print(arena, "{s}, ", .{name}) catch return name;
    words.appendSlice(arena, switch (reading.projection) {
        .globe => "globe",
        .flat => "map",
    }) catch return name;
    if (reading.region) |country| words.print(arena, ", {s}", .{country.label}) catch return name;
    for (reading.blips) |shown| {
        if (shown.name().len > 0) words.print(arena, ", {s}", .{shown.name()}) catch return name;
    }
    return words.items;
}

test "coordinates print with their side" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const cases = [_]struct { LatLon, []const u8 }{
        .{ .{ .lat = 15.72, .lon = 29.4 }, "15.7N 29.4E" },
        .{ .{ .lat = -3, .lon = -103.8 }, "03.0S 103.8W" },
        .{ .{ .lat = 0.25, .lon = 0 }, "00.3N 00.0E" },
    };
    for (cases) |case| try std.testing.expectEqualStrings(case[1], print(arena.allocator(), case[0]));
}

test "the nearest country is across the date line" {
    var all: [countries.all.len]usize = undefined;
    for (&all, 0..) |*index, i| index.* = i;
    try std.testing.expectEqualStrings("TUV", countries.all[nearest(&all, 179.9)].id);
    try std.testing.expectEqualStrings("WLF", countries.all[nearest(&all, -178.3)].id);
    try std.testing.expectEqual(0, nearest(&.{}, 0));
}

test "a description lists what is on it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const reading: Reading = .{
        .projection = .flat,
        .center = home,
        .blips = &.{.{ .id = "mad", .place = .{ .lat = 40.4, .lon = -3.7 }, .tag = "MAD" }},
        .selected = null,
        .region = countries.all[sphere.find("BRA").?],
    };
    try std.testing.expectEqualStrings("World, map, Brazil, MAD", describe(arena.allocator(), "World", reading));
}

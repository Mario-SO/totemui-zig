//! Contacts around a center, with a sweep that passes over them.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const anchor = @import("../internal/anchor.zig");
const blip = @import("blip.zig");
const contract = @import("../internal/contract.zig");
const controls = @import("../kit/control.zig");
const depth = @import("../parallax.zig");
const frames = @import("../internal/frame.zig");
const grid = @import("grid.zig");
const identity = @import("../internal/identity.zig");
const layout = @import("../kit/layout.zig");
const position = @import("../internal/position.zig");
const range = @import("../internal/range.zig");
const text = @import("../kit/text.zig");
const Clock = @import("../clock.zig").Clock;
const Painter = @import("../kit/pixels.zig").Painter;

const Pixel = position.Pixel;
const Point = types.Point;

pub const Sweep = enum { scanning, still, off };

pub const Blip = struct {
    id: []const u8,
    /// From -64 to 64 on both axes.
    point: Point,
    kind: blip.Kind,
    tone: ?types.Tone = null,
    tag: ?[]const u8 = null,
    /// Accessible name when the blip can be selected. Null is the tag or the id.
    label: ?[]const u8 = null,
};

pub const Reading = struct {
    blips: []const Blip,
    sweep: Sweep,
    angle: f64,
    selected: ?[]const u8,
};

/// Places the content of an overlay with the same projection that the blips use.
pub const Plot = struct {
    /// Side of the plot in pixels.
    size: u31,

    pub fn project(plot: Plot, point: Point) Pixel {
        return contract.check("scope", position.project(point, position.pad_range, position.pad_range, plot.size));
    }
};

pub const RangeGrid = struct {
    system: grid.System = .polar,
    point: ?Point = null,
    previous: ?Point = null,
    trail: ?[]const Point = null,
    /// Null is every default except the center, which stays clear.
    om: ?grid.Om = null,
};

pub const Om = struct {
    /// The rings behind the blips.
    range_grid: union(enum) { off, on, with: RangeGrid } = .on,
    tags: bool = false,
    /// `.on` prints SCOPE in the corner.
    caption: union(enum) { off, on, custom: types.Region(Reading) } = .off,
};

pub const Props = struct {
    blips: []const Blip,
    sweep: Sweep = .scanning,
    /// Clockwise degrees from twelve o'clock. An angle of your own stops the clock.
    angle: ?f64 = null,
    /// Moves the sweep, a turn every six seconds. Null is a clock of its own at 15 fps.
    clock: ?*Clock = null,
    /// Side of the square plot in whole pixels. Points still run from -64 to 64.
    size: f64 = position.plot_size,
    /// The id of the selected blip.
    selected: ?[]const u8 = null,
    /// Point this at your selection to make every blip a button. The scope writes ids of
    /// `blips` here, slices that must outlive the frame, and reads them from here instead of `selected`.
    selection: ?*?[]const u8 = null,
    /// Draw vectors, zones or callouts in plot pixels. They sit under the blips and ignore the
    /// pointer.
    overlay: ?types.Region(Plot) = null,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

const State = struct { clock: Clock, phase: f64 };

const degrees_per_ms = 0.06;
const still_angle = 45;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const arena = dvui.currentWindow().arena();
    contract.require("scope", std.math.isFinite(props.angle orelse 0), "expected a finite angle");
    const plot: Plot = .{ .size = contract.check("scope", range.pixels(props.size, 48)) };
    const length: f32 = @floatFromInt(plot.size);

    const state = dvui.dataGetPtrDefault(
        null,
        frames.idOf(src, opts),
        "_scope",
        State,
        .{ .clock = .init(.fps15), .phase = 0 },
    );
    var frame: frames.Frame(Reading) = .init(src, "Scope", props.regions, read(props, state), opts);
    defer frame.deinit();
    const box = layout.row(@src(), .{}, .{
        .name = "Scope plot",
        .role = if (props.selection == null) .image else .group,
        .label = .{ .text = describe(arena, props) },
        .min_size_content = .all(length),
        .max_size_content = .{ .w = length, .h = length },
    });
    defer box.deinit();
    // Off the screen the sweep rests, and so does the app.
    if (props.sweep == .scanning and props.angle == null and !dvui.reduce_motion and box.wd.visible()) {
        const clock = props.clock orelse &state.clock;
        state.phase = @mod(state.phase + clock.tick(.motion) * degrees_per_ms, 360);
    }

    // Everything on the plot touches its neighbors.
    var tight = theme.current().*;
    tight.gap = 0;
    const outer = theme.set(tight);
    defer _ = theme.set(outer);

    const rs = box.wd.contentRectScale();
    var painter: Painter = .init(rs);
    const clip = dvui.clip(painter.physical(0, 0, length, length));
    defer dvui.clipSet(clip);
    const buttons: []controls.Control = if (props.selection) |selection| press(arena, props, plot, selection) else &.{};
    frame.reading = read(props, state);
    const reading = frame.reading;

    painter.rect(0, 0, length, length, theme.current().ink);
    painter.finish();
    switch (props.om.range_grid) {
        .off => {},
        .on => drawRange(@src(), .{}, plot),
        .with => |shown| drawRange(@src(), shown, plot),
    }
    if (props.sweep != .off) {
        for (1..8) |behind| {
            const lag = @as(f64, @floatFromInt(behind)) * 360 / 32;
            var trail: Radial = .init(reading.angle - lag, length);
            while (trail.next()) |at| {
                if (@mod(at.x + at.y, 2) == 0) painter.rect(at.x, at.y, 1, 1, theme.current().line);
            }
        }
        var sweep: Radial = .init(reading.angle, length / 2);
        while (sweep.next()) |at| painter.rect(2 * at.x, 2 * at.y, 2, 2, theme.tone(.green));
        painter.finish();
    }
    if (props.overlay) |overlay| {
        // A layer of a parallax field ignores the pointer, and one that is disabled never moves.
        const full: dvui.Options = .{ .rect = .{ .w = length, .h = length } };
        const field = depth.parallax(@src(), .{ .clock = &state.clock, .disabled = true }, full);
        defer field.deinit();
        const layer = depth.layer(@src(), .{}, full);
        defer layer.deinit();
        overlay.draw(plot);
    }
    for (props.blips, 0..) |shown, i| {
        drawBlip(rs, props, shown, plot, if (buttons.len > 0) &buttons[i] else null);
    }
    for (buttons) |*button| button.deinit();
    drawCaption(@src(), props, reading, length);
    painter.border(0, 0, length, length, 1, theme.current().line);
    painter.finish();
}

fn read(props: Props, state: *const State) Reading {
    return .{
        .blips = props.blips,
        .sweep = props.sweep,
        .angle = props.angle orelse if (props.sweep == .still) still_angle else state.phase,
        .selected = if (props.selection) |selection| selection.* else props.selected,
    };
}

fn drawRange(src: std.lang.SourceLocation, shown: RangeGrid, plot: Plot) void {
    grid.draw(src, .{
        .system = shown.system,
        .point = shown.point,
        .previous = shown.previous,
        .trail = shown.trail,
        .x_range = position.pad_range,
        .y_range = position.pad_range,
        .size = @floatFromInt(plot.size),
        .om = shown.om orelse .{ .center = false },
    }, .{ .rect = .all(0) });
}

const button_size = 17;
const tag_height = 15;

/// Let every blip handle the pointer and the keyboard. A blip on top of others comes first.
fn press(arena: std.mem.Allocator, props: Props, plot: Plot, selection: *?[]const u8) []controls.Control {
    const buttons = arena.alloc(controls.Control, props.blips.len) catch return &.{};
    for (buttons, props.blips) |*button, shown| {
        const at = plot.project(shown.point);
        const name = shown.label orelse shown.tag orelse shown.id;
        var area = face(at);
        // The tag is a part of the button.
        if (props.om.tags) if (shown.tag) |tag| {
            area = area.unionWith(tagRect(plot, at, text.body.width(tag)));
        };
        button.init(@src(), .{ .size = .{} }, .{
            .id_extra = identity.extra(shown.id),
            .rect = area,
            .label = .{ .text = arena.print("Select {s}", .{name}) catch name },
        });
    }
    var i = buttons.len;
    while (i > 0) {
        i -= 1;
        if (buttons[i].click() != null) selection.* = props.blips[i].id;
    }
    for (buttons, props.blips) |*button, shown| access.toggled(&button.wd, isSelected(selection.*, shown));
    return buttons;
}

fn isSelected(selected: ?[]const u8, shown: Blip) bool {
    return if (selected) |id| std.mem.eql(u8, id, shown.id) else false;
}

fn face(at: Pixel) dvui.Rect {
    const reach = (button_size - 1) / 2;
    return .{ .x = @floatFromInt(at.x - reach), .y = @floatFromInt(at.y - reach), .w = button_size, .h = button_size };
}

/// A tag sits on the side of its blip that faces the middle, and stays on the plot.
fn tagRect(plot: Plot, at: Pixel, text_width: f32) dvui.Rect {
    const width = text_width + 4;
    const x: f32 = @floatFromInt(at.x);
    const left = 2 * at.x > plot.size;
    return .{
        .x = if (left) x - 7 - width else x + 8,
        .y = @floatFromInt(@max(1, @min(at.y - 8, @as(i32, plot.size) - tag_height - 1))),
        .w = width,
        .h = tag_height,
    };
}

fn drawBlip(rs: dvui.RectScale, props: Props, shown: Blip, plot: Plot, button: ?*const controls.Control) void {
    const at = plot.project(shown.point);
    const tone = theme.tone(shown.tone orelse shown.kind.tone());
    const picture = shown.kind.picture();
    var painter: Painter = .init(rs);
    const middle: dvui.Point = .{ .x = @floatFromInt(at.x), .y = @floatFromInt(at.y) };
    painter.art(
        picture,
        anchor.start(middle.x + 0.5, @floatFromInt(picture.width)),
        anchor.start(middle.y + 0.5, @floatFromInt(picture.height)),
        tone,
    );
    if (button) |control| {
        const ring: ?types.Tone = if (control.ring())
            .blue
        else if (isSelected(props.selection.?.*, shown))
            .pink
        else if (control.hovered)
            .muted
        else
            null;
        const around = face(at).outsetAll(1);
        if (ring) |name| painter.border(around.x, around.y, around.w, around.h, 1, theme.tone(name));
    }
    const tag = if (props.om.tags) shown.tag orelse "" else "";
    if (tag.len > 0) {
        const area = tagRect(plot, at, text.body.width(tag));
        painter.rect(area.x, area.y, area.w, area.h, tone);
        painter.finish();
        text.paint(rs, tag, area.x + 2, area.y, .{ .color = theme.current().ink });
    }
    painter.finish();
}

fn drawCaption(src: std.lang.SourceLocation, props: Props, reading: Reading, length: f32) void {
    if (props.om.caption == .off) return;
    const caption = layout.column(src, .{}, .{
        .rect = .{ .x = 3, .y = length - 17, .h = tag_height },
        .padding = .{ .x = 1 },
        .min_size_content = .{ .w = 42 },
    });
    defer caption.deinit();
    var painter: Painter = .init(caption.wd.borderRectScale());
    painter.rect(0, 0, caption.wd.borderRect().w, tag_height, theme.current().ink);
    painter.finish();
    switch (props.om.caption) {
        .off => unreachable,
        .on => text.draw(@src(), "SCOPE", .{ .color = theme.tone(.muted) }, .{}),
        .custom => |region| region.draw(reading),
    }
}

fn describe(arena: std.mem.Allocator, props: Props) []const u8 {
    const name = switch (props.sweep) {
        .off => "scope",
        .scanning => "scanning scope",
        .still => "still scope",
    };
    var parts: std.ArrayList(u8) = .empty;
    parts.appendSlice(arena, name) catch return name;
    for (props.blips) |shown| {
        const tag = if (props.om.tags) shown.tag orelse "" else "";
        parts.print(arena, ", {s}{s}{t} X {d} Y {d}", .{
            tag, if (tag.len > 0) " " else "", shown.kind, shown.point.x, shown.point.y,
        }) catch return name;
    }
    return parts.items;
}

/// The pixels from the center out to the rim, at an angle.
const Radial = struct {
    at: Pixel,
    tip: Pixel,
    /// Distance to cover on each axis, and what the line owes to the other one.
    dx: i32,
    dy: i32,
    slope_error: i32,
    state: enum { start, walk, done } = .start,

    /// Share of the plot's side that the sweep covers.
    const reach = 0.42;

    fn init(degrees: f64, side: f64) Radial {
        const center = side / 2;
        const angle = degrees * std.math.pi / 180;
        const start: i32 = @intFromFloat(@floor(center));
        const tip: Pixel = .{
            .x = @intFromFloat(range.round(center + @sin(angle) * side * reach)),
            .y = @intFromFloat(range.round(center - @cos(angle) * side * reach)),
        };
        const dx: i32 = @intCast(@abs(tip.x - start));
        const dy: i32 = @intCast(@abs(tip.y - start));
        return .{ .at = .{ .x = start, .y = start }, .tip = tip, .dx = dx, .dy = dy, .slope_error = dx - dy };
    }

    fn next(radial: *Radial) ?Pixel {
        switch (radial.state) {
            .start => radial.state = .walk,
            .walk => {
                const twice = 2 * radial.slope_error;
                if (twice > -radial.dy) {
                    radial.slope_error -= radial.dy;
                    radial.at.x += std.math.sign(radial.tip.x - radial.at.x);
                }
                if (twice < radial.dx) {
                    radial.slope_error += radial.dx;
                    radial.at.y += std.math.sign(radial.tip.y - radial.at.y);
                }
            },
            .done => return null,
        }
        if (std.meta.eql(radial.at, radial.tip)) radial.state = .done;
        return radial.at;
    }
};

test "a radial runs from the center to the rim" {
    for ([_]f64{ 0, 30, 45, 90, 137, 222.5, 300 }) |angle| {
        var radial: Radial = .init(angle, 128);
        try std.testing.expectEqual(Pixel{ .x = 64, .y = 64 }, radial.next().?);
        var last: Pixel = undefined;
        var count: usize = 1;
        while (radial.next()) |at| : (count += 1) last = at;
        try std.testing.expectEqual(radial.tip, last);
        try std.testing.expectEqual(@max(@abs(last.x - 64), @abs(last.y - 64)) + 1, count);
    }
}

test "a tag faces the middle and stays on the plot" {
    const plot: Plot = .{ .size = 128 };
    const right = tagRect(plot, .{ .x = 100, .y = 2 }, 16);
    try std.testing.expectEqual(dvui.Rect{ .x = 73, .y = 1, .w = 20, .h = 15 }, right);
    const left = tagRect(plot, .{ .x = 10, .y = 127 }, 16);
    try std.testing.expectEqual(dvui.Rect{ .x = 18, .y = 112, .w = 20, .h = 15 }, left);
}

test "a description lists the blips" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var props: Props = .{
        .blips = &.{.{ .id = "1", .point = .{ .x = -30, .y = 28 }, .kind = .plus, .tag = "A1" }},
        .sweep = .off,
    };
    try std.testing.expectEqualStrings("scope, plus X -30 Y 28", describe(arena.allocator(), props));
    props.sweep = .still;
    props.om.tags = true;
    try std.testing.expectEqualStrings("still scope, A1 plus X -30 Y 28", describe(arena.allocator(), props));
}

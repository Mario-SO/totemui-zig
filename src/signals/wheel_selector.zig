//! One choice from a circle of them, aimed at with the pointer.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const anchor = @import("../internal/anchor.zig");
const controls = @import("../kit/control.zig");
const dim = @import("../internal/dim.zig");
const frames = @import("../internal/frame.zig");
const identity = @import("../internal/identity.zig");
const idea_wheel = @import("../readouts/idea_wheel.zig");
const keys = @import("../internal/keys.zig");
const layout = @import("../kit/layout.zig");
const range = @import("../internal/range.zig");
const wheel_slot = @import("../readouts/wheel_slot.zig");
const Painter = @import("../kit/pixels.zig").Painter;

pub const Item = idea_wheel.Item;

pub const Reading = struct {
    label: []const u8,
    items: []const Item,
    value: []const u8,
    selected: ?Item,
    /// The item under the needle while the pointer aims.
    aimed: ?Item,
    disabled: bool,
};

pub const Om = struct {
    /// Labels around the dial.
    slots: bool = true,
    needle: bool = true,
    caption: bool = false,
};

pub const Props = struct {
    label: []const u8,
    /// Evenly spaced, clockwise from twelve o'clock.
    items: []const Item,
    /// The id of the selected item. The wheel writes ids from `items` here: the slices
    /// themselves, which must outlive the frame.
    value: *[]const u8,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Result = types.Result(Reading, []const u8);

/// The size with labels around the dial.
const full: dvui.Size = .{ .w = 254, .h = 192 };
/// Closer to the hub than this, the pointer has no direction.
const hub = 6;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    var result: Result = .{ .reading = read(props, null) };
    var frame: frames.Frame(Reading) = .init(src, "WheelSelector", props.regions, result.reading, frames.outside(opts));
    defer frame.deinit();

    const caption: f32 = if (props.om.caption) idea_wheel.caption_height else 0;
    const size: dvui.Size = if (props.om.slots) full else .{ .w = idea_wheel.dial, .h = idea_wheel.dial + caption };
    const box = layout.row(@src(), .{}, .{ .min_size_content = size });
    defer box.deinit();

    var inside = frames.inside(opts, props.label);
    inside.rect = .{ .w = size.w, .h = size.h };
    inside.role = opts.role orelse .slider;
    var control: controls.Control = undefined;
    control.init(@src(), .{
        .size = size,
        .disabled = props.disabled,
        .keys = .{ .travel = true },
        .cursor = .crosshair,
    }, inside);
    defer control.deinit();

    const before = props.value.*;
    const aim = dvui.dataGetPtrDefault(null, control.wd.id, "_aim", Aim, .{});
    // A caption hangs below the dial and does not move the hub.
    const middle: dvui.Point = .{ .x = size.w / 2, .y = if (props.om.slots) full.h / 2 else idea_wheel.dial / 2 };
    const source = handle(&control, props, aim, middle);
    result = .{
        .changed = !std.mem.eql(u8, before, props.value.*),
        .reading = read(props, aim.angle),
    };
    if (result.changed) result.commit = .{ .value = props.value.*, .source = source.? };
    frame.reading = result.reading;
    describe(&control, props);

    const outer = theme.set(dim.tokens(props.disabled));
    defer _ = theme.set(outer);
    const shown = result.reading.aimed orelse result.reading.selected;
    const wheel: idea_wheel.Props = .{
        .items = props.items,
        .selection = if (shown) |item| item.id else "",
        .angle = aim.angle,
        .om = .{ .needle = props.om.needle, .caption = props.om.caption },
    };
    if (props.om.slots) {
        const dial = anchor.centered(@src(), full.w / 2, full.h / 2, .{});
        idea_wheel.draw(@src(), wheel, .{});
        dial.deinit();
        for (props.items, 0..) |item, i| {
            const at = slotCenter(i, props.items.len);
            const slot = anchor.centered(@src(), at.x, at.y, .{ .id_extra = identity.extra(item.id) });
            defer slot.deinit();
            const lit = if (shown) |chosen| std.mem.eql(u8, chosen.id, item.id) else false;
            wheel_slot.draw(@src(), .{
                .label = item.label,
                .state = if (lit) .selected else .idle,
                .om = .{ .pinned = item.pinned },
            }, .{});
        }
    } else idea_wheel.draw(@src(), wheel, .{ .rect = .all(0) });
    if (control.ring() and !control.pressed()) {
        var painter: Painter = .init(control.wd.contentRectScale());
        // The outline goes around the wheel, not on it.
        painter.border(-1, -1, size.w + 2, size.h + 2, 1, theme.tone(.blue));
        painter.finish();
    }
    return result;
}

/// Where the pointer points, in clockwise degrees from twelve o'clock.
const Aim = struct {
    angle: ?f64 = null,
    /// The pointer when it last moved. Until it moves again, a key can put the needle back.
    seen: dvui.Point.Physical = .{},

    fn at(aim: *Aim, x: f32, y: f32, middle: dvui.Point) void {
        const dx: f64 = x - middle.x;
        const dy: f64 = y - middle.y;
        const degrees = std.math.atan2(dx, -dy) * 180 / std.math.pi;
        aim.angle = if (std.math.hypot(dx, dy) < hub) null else @mod(degrees + 360, 360);
    }
};

fn handle(control: *controls.Control, props: Props, aim: *Aim, middle: dvui.Point) ?types.Source {
    var source: ?types.Source = null;
    // The needle follows a pointer that only passes over, so look at where it is. Presses and
    // releases come after, because they may end the aim.
    const mouse = dvui.currentWindow().mouse_pt;
    if (!props.disabled and !std.meta.eql(mouse, aim.seen)) {
        aim.seen = mouse;
        const point = control.wd.contentRectScale().pointFromPhysical(mouse);
        aim.at(point.x, point.y, middle);
    }
    while (control.next()) |input| switch (input) {
        .press, .drag => |pointer| aim.at(pointer.x, pointer.y, middle),
        .release => |pointer| {
            aim.at(pointer.x, pointer.y, middle);
            if (aim.angle) |angle| if (props.items.len > 0) {
                props.value.* = props.items[slotAt(angle, props.items.len)].id;
                source = .pointer;
            };
            aim.angle = null;
        },
        .cancel => aim.angle = null,
        .key => |key| if (stride(props, key)) |index| {
            control.consume();
            props.value.* = props.items[index].id;
            source = .keyboard;
            aim.angle = null;
        },
        else => {},
    };
    if (props.disabled or !(control.hovered or control.pressed())) aim.angle = null;
    return source;
}

fn stride(props: Props, key: dvui.Event.Key) ?usize {
    if (!keys.plain(key)) return null;
    const count = props.items.len;
    if (count == 0) return null;
    const at = Item.find(props.items, props.value.*);
    return switch (key.code) {
        .right, .up => if (at) |i| (i + 1) % count else 0,
        .left, .down => if (at) |i| (i + count - 1) % count else count - 1,
        .home => 0,
        .end => count - 1,
        else => null,
    };
}

fn read(props: Props, angle: ?f64) Reading {
    const index = Item.find(props.items, props.value.*);
    return .{
        .label = props.label,
        .items = props.items,
        .value = props.value.*,
        .selected = if (index) |i| props.items[i] else null,
        .aimed = if (props.items.len == 0) null else if (angle) |a| props.items[slotAt(a, props.items.len)] else null,
        .disabled = props.disabled,
    };
}

fn describe(control: *const controls.Control, props: Props) void {
    const index = Item.find(props.items, props.value.*);
    access.range(&control.wd, .{
        .value = @floatFromInt(if (index) |i| i + 1 else 1),
        .min = 1,
        .max = @floatFromInt(@max(1, props.items.len)),
    });
    const name = if (index) |i| props.items[i].label else "None";
    if (control.wd.accesskit_node()) |node| dvui.AccessKit.nodeSetValueWithLength(node, name.ptr, name.len);
}

fn slotAt(angle: f64, count: usize) usize {
    const slot = range.round(angle * @as(f64, @floatFromInt(count)) / 360);
    return @as(usize, @intFromFloat(slot)) % count;
}

/// Slot centers sit where a ray from the hub meets a rounded box, so wide labels clear the dial.
fn slotCenter(index: usize, count: usize) dvui.Point {
    const angle = @as(f64, @floatFromInt(index)) * 2 * std.math.pi / @as(f64, @floatFromInt(count));
    const x = @sin(angle);
    const y = @cos(angle);
    const along = std.math.pow(f64, x * x * x * x + y * y * y * y, -0.25);
    return .{
        .x = @floatCast(range.round(full.w / 2 + x * along * 90)),
        .y = @floatCast(range.round(full.h / 2 - y * along * 82)),
    };
}

test "slots sit on a rounded box, clockwise from the top" {
    try std.testing.expectEqual(dvui.Point{ .x = 127, .y = 14 }, slotCenter(0, 8));
    try std.testing.expectEqual(dvui.Point{ .x = 217, .y = 96 }, slotCenter(2, 8));
    try std.testing.expectEqual(dvui.Point{ .x = 203, .y = 27 }, slotCenter(1, 8));
}

test "an angle picks the nearest slot and wraps" {
    try std.testing.expectEqual(0, slotAt(22, 8));
    try std.testing.expectEqual(1, slotAt(23, 8));
    try std.testing.expectEqual(0, slotAt(350, 8));
}

test "keys go around, and start at an end when nothing is selected" {
    const items = [_]Item{ .{ .id = "n", .label = "N" }, .{ .id = "e", .label = "E" }, .{ .id = "s", .label = "S" } };
    var value: []const u8 = "s";
    const props: Props = .{ .label = "WAY", .items = &items, .value = &value };
    const key = struct {
        fn press(code: dvui.enums.Key) dvui.Event.Key {
            return .{ .code = code, .action = .down, .mod = .none };
        }
    };
    try std.testing.expectEqual(0, stride(props, key.press(.right)).?);
    try std.testing.expectEqual(1, stride(props, key.press(.down)).?);
    value = "";
    try std.testing.expectEqual(0, stride(props, key.press(.up)).?);
    try std.testing.expectEqual(2, stride(props, key.press(.left)).?);
}

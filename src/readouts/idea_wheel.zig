//! A dial whose needle points at one of a few directions.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const layout = @import("../internal/layout.zig");
const range = @import("../internal/range.zig");
const ring = @import("../internal/ring.zig");
const text = @import("../internal/text.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const Item = struct {
    id: []const u8,
    label: []const u8,
    pinned: bool = false,

    pub fn find(items: []const Item, id: []const u8) ?usize {
        for (items, 0..) |item, i| if (std.mem.eql(u8, item.id, id)) return i;
        return null;
    }
};

pub const Reading = struct {
    items: []const Item,
    selection: []const u8,
    selected: ?Item,
};

pub const Om = struct { needle: bool = true, caption: bool = true };

pub const Props = struct {
    /// Evenly spaced slots, clockwise from twelve o'clock.
    items: []const Item,
    /// The id of an item. Any other id leaves the dial without a needle.
    selection: []const u8,
    /// Needle angle in clockwise degrees from twelve o'clock. Null rests it on the selection.
    angle: ?f64 = null,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

/// Side of the dial.
pub const dial = 112;
pub const caption_height = 15;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const index = Item.find(props.items, props.selection);
    const reading: Reading = .{
        .items = props.items,
        .selection = props.selection,
        .selected = if (index) |i| props.items[i] else null,
    };
    var frame: Frame(Reading) = .init(src, "IdeaWheel", props.regions, reading, opts);
    defer frame.deinit();
    const wheel = layout.column(@src(), .{}, .{});
    defer wheel.deinit();
    drawDial(@src(), props, index);
    if (props.om.caption) text.draw(@src(), "WHEEL", .{ .color = theme.tone(.muted) }, .{ .padding = .{ .y = 1, .h = 1 } });
}

fn drawDial(src: std.lang.SourceLocation, props: Props, index: ?usize) void {
    const name = if (index) |i|
        dvui.currentWindow().arena().print("Wheel, {s}", .{props.items[i].label}) catch "Wheel"
    else
        "Wheel";
    var wd: dvui.WidgetData = .init(src, .{}, .{
        .name = "Dial",
        .role = .image,
        .label = .{ .text = name },
        .min_size_content = .all(dial),
    });
    wd.register();
    const tokens = theme.current();
    var painter: Painter = .init(wd.contentRectScale());
    painter.rect(0, 0, dial, dial, tokens.ink);
    painter.border(0, 0, dial, dial, 1, tokens.line);
    for ([_]f32{ 38.5, 21.5 }) |radius| ring.draw(&painter, dial / 2, dial / 2, radius, tokens.muted);
    if (props.om.needle) if (index) |i| {
        const given = if (props.angle) |angle| std.math.isFinite(angle) else false;
        const rest = @as(f64, @floatFromInt(i * 360)) / @as(f64, @floatFromInt(props.items.len));
        drawNeedle(&painter, .at(if (given) props.angle.? else rest));
    };
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

/// The needle lives on a grid of blocks, two pixels each, with the hub at the origin.
const block = 2;

const Needle = struct {
    x: i32,
    y: i32,

    const reach = 22;

    fn at(degrees: f64) Needle {
        const radians = degrees * std.math.pi / 180;
        return .{ .x = whole(reach * @sin(radians)), .y = whole(-reach * @cos(radians)) };
    }

    fn steps(needle: Needle) i32 {
        return @intCast(@max(@abs(needle.x), @abs(needle.y)));
    }

    fn along(needle: Needle, step: i32) Needle {
        const count: f64 = @floatFromInt(needle.steps());
        return .{
            .x = whole(@as(f64, @floatFromInt(needle.x * step)) / count),
            .y = whole(@as(f64, @floatFromInt(needle.y * step)) / count),
        };
    }
};

fn drawNeedle(painter: *Painter, needle: Needle) void {
    const paper = theme.tone(.paper);
    var step: i32 = 0;
    while (step <= needle.steps()) : (step += 1) {
        const at = needle.along(step);
        square(painter, at.x, at.y, 0, paper);
    }
    square(painter, 0, 0, 1, paper);
    square(painter, 0, 0, 0, theme.current().line);
    square(painter, needle.x, needle.y, 1, paper);
}

/// A block, with a rim of more blocks around it.
fn square(painter: *Painter, x: i32, y: i32, rim: i32, color: dvui.Color) void {
    const side = (2 * rim + 1) * block;
    painter.rect(dial / 2 + (x - rim) * block, dial / 2 + (y - rim) * block, side, side, color);
}

fn whole(number: f64) i32 {
    return @intFromFloat(range.round(number));
}

test "the needle turns clockwise from twelve o'clock" {
    try std.testing.expectEqual(Needle{ .x = 0, .y = -22 }, Needle.at(0));
    try std.testing.expectEqual(Needle{ .x = 22, .y = 0 }, Needle.at(90));
    try std.testing.expectEqual(Needle{ .x = -16, .y = 16 }, Needle.at(225));
    try std.testing.expectEqual(Needle{ .x = 11, .y = 0 }, Needle.at(90).along(11));
}

test "an unknown id selects nothing" {
    const items = [_]Item{ .{ .id = "n", .label = "N" }, .{ .id = "s", .label = "S" } };
    try std.testing.expectEqual(1, Item.find(&items, "s").?);
    try std.testing.expectEqual(null, Item.find(&items, "w"));
}

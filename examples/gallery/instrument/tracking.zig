//! A scope with a leader from each target to its tag.
const std = @import("std");
const totemui = @import("totemui");
const data = @import("data.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const Painter = totemui.kit.pixels.Painter;

pub const Props = struct {
    clock: *totemui.Clock,
    scanning: bool = true,
    /// Hold the sweep at an angle. Null lets the clock move it.
    angle: ?f64 = null,
    labels: bool = true,
};

pub const size: dvui.Size = .{ .w = 296, .h = 192 };
const scope_at: dvui.Point = .{ .x = 18, .y = 32 };
const tags_at: dvui.Point = .{ .x = 215, .y = 15 };
const tag_pitch = 34;
/// Where the leaders end, on a line along the tags.
const rail = 206.5;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const plot: dvui.Options = .{ .name = "Tracking", .min_size_content = size, .max_size_content = .size(size) };
    const box = dvui.overlay(src, plot.override(opts));
    defer box.deinit();
    const placed: dvui.Options = .{ .rect = .{ .x = scope_at.x, .y = scope_at.y, .w = 128, .h = 128 } };
    totemui.scope(@src(), .{
        .blips = &data.targets,
        .sweep = if (props.scanning) .scanning else .still,
        .angle = props.angle,
        .clock = props.clock,
    }, placed);
    if (!props.labels) return;

    var painter: Painter = .init(box.data().contentRectScale());
    for (leaders) |leader| leader.paint(&painter);
    painter.rect(rail, 16, 1, 160, totemui.theme.tone(.muted));
    painter.finish();
    for (data.targets, data.values, 0..) |target, value, i| {
        const place: dvui.Point = .{ .x = tags_at.x, .y = tags_at.y + @as(f32, @floatFromInt(i * tag_pitch)) };
        const row = layout.row(@src(), .{}, .{
            .id_extra = i,
            .rect = .{ .x = place.x, .y = place.y, .w = size.w - place.x, .h = tag_pitch },
        });
        defer row.deinit();
        totemui.dataTag(@src(), .{
            .title = titles[i],
            .value = .{ .number = value },
            .state = if (std.mem.eql(u8, target.id, "02")) .selected else if (std.mem.eql(u8, target.id, "05")) .pinned else .idle,
            .om = .{ .leader = false },
        }, .{});
    }
}

const titles = titles: {
    var list: [data.targets.len][]const u8 = undefined;
    for (&list, data.targets) |*title, target| title.* = "IDEA " ++ target.id;
    const final = list;
    break :titles final;
};

/// A line from a target, and level from where it bends to the tags.
const Leader = struct {
    from: dvui.Point,
    bend: dvui.Point,

    /// The originals are drawn at twice the size, so a dot of these lines is half a pixel wide.
    const dot = 0.5;

    fn paint(leader: Leader, painter: *Painter) void {
        const color = totemui.theme.current().line;
        const run = leader.bend.x - leader.from.x;
        const rise = leader.bend.y - leader.from.y;
        var x: f32 = 0;
        while (x < run) : (x += dot) {
            const y = leader.from.y + rise * x / run;
            painter.rect(leader.from.x + x, y, dot, dot, color);
        }
        painter.rect(leader.bend.x, leader.bend.y, rail - leader.bend.x, dot, color);
    }
};

const leaders = [_]Leader{
    .{ .from = .{ .x = 52, .y = 67.75 }, .bend = .{ .x = 163, .y = 20.75 } },
    .{ .from = .{ .x = 101.5, .y = 81.25 }, .bend = .{ .x = 163, .y = 54.75 } },
    .{ .from = .{ .x = 58.5, .y = 103.25 }, .bend = .{ .x = 163, .y = 88.75 } },
    .{ .from = .{ .x = 119.5, .y = 120.75 }, .bend = .{ .x = 163, .y = 122.75 } },
    .{ .from = .{ .x = 82.5, .y = 138.25 }, .bend = .{ .x = 163, .y = 156.75 } },
};

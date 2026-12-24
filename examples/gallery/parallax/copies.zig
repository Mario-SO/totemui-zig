//! The three copies of the strip. All of them edit the same channel.
const std = @import("std");
const totemui = @import("totemui");
const channel_strip = @import("../recipes/channel_strip.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const Painter = totemui.kit.pixels.Painter;
const FieldProps = @typeInfo(@TypeOf(totemui.parallax)).@"fn".param_types[1].?;

pub const Depth = enum {
    half,
    full,

    fn of(depth: Depth, full: f64) f64 {
        return switch (depth) {
            .half => full / 2,
            .full => full,
        };
    }
};

pub const Scene = struct {
    strip: channel_strip.Props,
    depth: Depth,
    field: FieldProps,
};

/// Space around the strip.
pub const padding = 12;
const least_width = 280;
/// How far the backdrop reaches past what it lies behind.
const reach = 4;

/// Nothing moves. The backdrop reaches past the frame itself.
pub fn still(src: std.lang.SourceLocation, scene: Scene) void {
    const copy = open(src, "STILL");
    defer copy.deinit();
    const frame = layout.column(@src(), .{}, .{
        .padding = .all(padding),
        .min_size_content = .width(least_width - 2 * padding),
        .tag = "parallax-still",
    });
    defer frame.deinit();
    const area = around(frame.wd.borderRect().justSize());
    const rs = frame.wd.borderRectScale().rectToRectScale(area);
    drawBackdrop(rs, area.size());
    channel_strip.draw(@src(), scene.strip);
    drawMarks(rs, area.size());
}

/// The backdrop and the marks move. The controls between them do not.
pub fn decorative(src: std.lang.SourceLocation, scene: Scene) void {
    const copy = open(src, "DECORATIVE");
    defer copy.deinit();
    const field = totemui.parallax(@src(), scene.field, .{ .margin = .all(padding), .tag = "parallax-decor" });
    defer field.deinit();
    drawLayer(@src(), field, scene.depth.of(-1), drawBackdrop);
    {
        const strip = layout.row(@src(), .{}, .{});
        defer strip.deinit();
        channel_strip.draw(@src(), scene.strip);
    }
    drawLayer(@src(), field, scene.depth.of(1), drawMarks);
}

/// Every part of the strip has a depth of its own, and still works.
pub fn live(src: std.lang.SourceLocation, scene: Scene) void {
    const copy = open(src, "INTERACTIVE");
    defer copy.deinit();
    const field = totemui.parallax(@src(), scene.field, .{ .margin = .all(padding), .tag = "parallax-live" });
    defer field.deinit();
    drawLayer(@src(), field, scene.depth.of(-1), drawBackdrop);
    {
        var props = scene.strip;
        props.gain_tag = "parallax-gain";
        props.monitor_tag = "parallax-monitor";
        const strip = channel_strip.open(@src(), props.room);
        defer strip.deinit();
        {
            const half = layout.column(@src(), .{ .gap = 8 }, .{});
            defer half.deinit();
            {
                const near = totemui.layer(@src(), .{ .depth = scene.depth.of(1), .interactive = true }, .{});
                defer near.deinit();
                channel_strip.drawGain(@src(), props, "Interactive channel gain");
            }
            const far = totemui.layer(@src(), .{ .depth = scene.depth.of(-0.5), .interactive = true }, .{});
            defer far.deinit();
            channel_strip.drawHistory(@src(), props.level);
        }
        const half = layout.column(@src(), .{ .gap = 24 }, .{});
        defer half.deinit();
        {
            const near = totemui.layer(@src(), .{ .depth = scene.depth.of(0.5), .interactive = true }, .{});
            defer near.deinit();
            channel_strip.drawMonitor(@src(), props, "INTERACTIVE MONITOR");
        }
        const far = totemui.layer(@src(), .{ .depth = scene.depth.of(-1), .interactive = true }, .{});
        defer far.deinit();
        channel_strip.drawOutput(@src(), props.level.output, "Interactive channel output");
    }
    drawLayer(@src(), field, scene.depth.of(1), drawMarks);
}

fn open(src: std.lang.SourceLocation, name: []const u8) *layout.Flex {
    const copy = layout.column(src, .{ .gap = 8 }, .{ .role = .group, .label = .{ .text = name } });
    totemui.label(@src(), .{ .text = name, .tone = .muted }, .{});
    return copy;
}

fn around(area: dvui.Rect) dvui.Rect {
    return area.outset(.all(reach));
}

/// A decorative layer over the whole field, with nothing on it but pixels.
fn drawLayer(
    src: std.lang.SourceLocation,
    field: anytype,
    depth: f64,
    comptime paint: fn (dvui.RectScale, dvui.Size) void,
) void {
    const layer = totemui.layer(src, .{ .depth = depth }, .{ .rect = field.bounds() });
    defer layer.deinit();
    const area = around(field.bounds());
    paint(layer.screenRectScale(area), area.size());
}

fn drawBackdrop(rs: dvui.RectScale, size: dvui.Size) void {
    // The lines cross, so mix the color instead of painting it translucent.
    const tokens = totemui.theme.current();
    const color = tokens.ink.lerp(tokens.line, 0.35);
    var painter: Painter = .init(rs);
    defer painter.finish();
    painter.border(0, 0, size.w, size.h, 1, color);
    var x: f32 = 1;
    while (x < size.w - 1) : (x += 16) painter.rect(x, 1, 1, size.h - 2, color);
    var y: f32 = 1;
    while (y < size.h - 1) : (y += 16) painter.rect(1, y, size.w - 2, 1, color);
}

fn drawMarks(rs: dvui.RectScale, size: dvui.Size) void {
    const color = totemui.theme.tone(.pink);
    const arm = 9;
    var painter: Painter = .init(rs);
    defer painter.finish();
    for ([_]f32{ 0, size.w - arm }, [_]f32{ 0, size.w - 1 }) |x, edge| {
        painter.rect(x, 0, arm, 1, color);
        painter.rect(x, size.h - 1, arm, 1, color);
        painter.rect(edge, 0, 1, arm, color);
        painter.rect(edge, size.h - arm, 1, arm, color);
    }
}

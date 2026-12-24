//! Events of several tracks over the same stretch of time.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const contract = @import("../internal/contract.zig");
const frames = @import("../internal/frame.zig");
const identity = @import("../internal/identity.zig");
const layout = @import("../kit/layout.zig");
const marker = @import("marker.zig");
const playhead = @import("playhead.zig");
const range = @import("../internal/range.zig");
const text = @import("../kit/text.zig");
const timeline = @import("../internal/timeline.zig");
const Painter = @import("../kit/pixels.zig").Painter;

pub const Event = struct {
    time: f64,
    shape: marker.Shape,
    tone: ?types.Tone = null,
    /// Secondary: a sparse view leaves it out.
    detail: bool = false,
};

pub const Track = struct { id: []const u8, label: []const u8, events: []const Event };
pub const Density = enum { full, sparse };

pub const Reading = struct {
    tracks: []const Track,
    window: types.Interval,
    density: Density,
};

/// A playhead at a time, in the same unit as the events. Outside the window it does not show.
pub const PlayheadProps = struct {
    at: f64,
    om: playhead.Om = .{},
    regions: types.Regions(playhead.Reading) = .{},
};

pub const Om = struct {
    labels: bool = true,
    playhead: types.Part(Reading, PlayheadProps) = .off,
};

pub const Props = struct {
    tracks: []const Track,
    window: types.Interval,
    /// Sparse hides only the events that you flagged as detail.
    density: Density = .full,
    /// Width of the plot in whole pixels, without its labels.
    length: f64 = 174,
    /// Room for the labels, which are cut off where it ends.
    labels_width: f32 = 26,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},

    fn shows(props: Props, event: Event) bool {
        return props.visible(event.time) and (props.density == .full or !event.detail);
    }

    fn visible(props: Props, at: f64) bool {
        return at >= props.window.start and at <= props.window.end;
    }

    fn pixel(props: Props, at: f64, width: u31) i32 {
        return contract.check("event_lanes", timeline.timePixel(at, props.window, width));
    }
};

const row_height = 20;
/// A playhead with less room than this to its right says NOW on the other side.
const tag_room = 32;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .tracks = props.tracks, .window = props.window, .density = props.density };
    const width = contract.check("event_lanes", range.pixels(props.length, 24));
    var frame: frames.Frame(Reading) = .init(src, "EventLanes", props.regions, reading, frames.outside(opts));
    defer frame.deinit();
    const height: f32 = @floatFromInt(props.tracks.len * row_height);
    if (props.om.labels) drawLabels(@src(), props, height);

    const defaults: dvui.Options = .{
        .name = "Event lanes",
        .role = .group,
        .min_size_content = .{ .w = @floatFromInt(width), .h = height },
    };
    const plot = layout.row(@src(), .{}, defaults.override(frames.inside(opts, "Events")));
    defer plot.deinit();
    const clip = dvui.clip(plot.wd.contentRectScale().r);
    defer dvui.clipSet(clip);
    for (props.tracks, 0..) |track, i| drawTrack(@src(), props, track, width, .{
        .id_extra = identity.extra(track.id),
        .rect = .{ .y = @floatFromInt(i * row_height), .w = @floatFromInt(width), .h = row_height },
    });
    if (props.tracks.len > 0) switch (props.om.playhead) {
        .off => {},
        .with => |shown| if (props.visible(shown.at)) drawPlayhead(@src(), shown, props.pixel(shown.at, width), width, height),
        .custom => |region| {
            const block = layout.row(@src(), .{}, .{ .rect = .{} });
            defer block.deinit();
            region.draw(reading);
        },
    };
}

fn drawLabels(src: std.lang.SourceLocation, props: Props, height: f32) void {
    var wd: dvui.WidgetData = .init(src, .{}, .{ .name = "Track labels", .min_size_content = .{ .w = props.labels_width, .h = height } });
    wd.register();
    const rs = wd.contentRectScale();
    const clip = dvui.clip(rs.r);
    for (props.tracks, 0..) |track, i| {
        text.paint(rs, track.label, 0, @floatFromInt(i * row_height + 4), .{ .color = theme.tone(.muted) });
    }
    dvui.clipSet(clip);
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

fn drawTrack(src: std.lang.SourceLocation, props: Props, track: Track, width: u31, opts: dvui.Options) void {
    const defaults: dvui.Options = .{ .name = "Track", .role = .image, .label = .{ .text = summary(props, track) } };
    var wd: dvui.WidgetData = .init(src, .{}, defaults.override(opts));
    wd.register();
    var painter: Painter = .init(wd.contentRectScale());
    painter.rect(0, row_height / 2, width, 1, theme.current().line);
    for (track.events) |event| if (props.shows(event)) {
        paintEvent(&painter, event.shape, event.tone, props.pixel(event.time, width), row_height / 2);
    };
    painter.finish();
}

fn drawPlayhead(src: std.lang.SourceLocation, props: PlayheadProps, x: i32, width: i32, height: f32) void {
    const label = dvui.currentWindow().arena().print("Playhead at {d}s", .{props.at}) catch "Playhead";
    const block = layout.row(src, .{}, .{
        .role = .image,
        .label = .{ .text = label },
        .rect = .{ .x = @floatFromInt(x - playhead.wake) },
    });
    defer block.deinit();
    playhead.draw(@src(), .{
        .treatment = .overlay,
        .height = height,
        .side = if (x + tag_room > width) .before else .after,
        .om = props.om,
        .regions = props.regions,
    }, .{});
}

/// Paint the marker of an event with its middle on a pixel.
pub fn paintEvent(painter: *Painter, shape: marker.Shape, tone: ?types.Tone, x: i32, y: i32) void {
    const picture = shape.picture();
    painter.art(picture, x - @divFloor(picture.width, 2), y - @divFloor(picture.height, 2), theme.tone(tone orelse shape.tone()));
}

/// What assistive technology reads for a track.
fn summary(props: Props, track: Track) []const u8 {
    var out: std.Io.Writer.Allocating = .init(dvui.currentWindow().arena());
    write(&out.writer, props, track) catch return track.label;
    return out.written();
}

fn write(out: *std.Io.Writer, props: Props, track: Track) std.Io.Writer.Error!void {
    try out.writeAll(track.label);
    var none = true;
    for (track.events) |event| if (props.shows(event)) {
        try out.print(", {t} at {d}s", .{ event.shape, event.time });
        none = false;
    };
    if (none) try out.writeAll(", no events");
}

test "a sparse view leaves out only the details" {
    const events = [_]Event{
        .{ .time = 1, .shape = .dot },
        .{ .time = 2, .shape = .tick, .detail = true },
        .{ .time = 9, .shape = .dot },
    };
    const track: Track = .{ .id = "hat", .label = "HAT", .events = &events };
    var props: Props = .{ .tracks = &.{track}, .window = .{ .start = 0, .end = 4 } };
    var buffer: [64]u8 = undefined;
    var full: std.Io.Writer = .fixed(&buffer);
    try write(&full, props, track);
    try std.testing.expectEqualStrings("HAT, dot at 1s, tick at 2s", full.buffered());

    props.density = .sparse;
    var sparse: std.Io.Writer = .fixed(&buffer);
    try write(&sparse, props, track);
    try std.testing.expectEqualStrings("HAT, dot at 1s", sparse.buffered());

    props.window = .{ .start = 20, .end = 30 };
    var empty: std.Io.Writer = .fixed(&buffer);
    try write(&empty, props, track);
    try std.testing.expectEqualStrings("HAT, no events", empty.buffered());
}

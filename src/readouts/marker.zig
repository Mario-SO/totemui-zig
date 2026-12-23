//! A small symbol for an event, a point or a legend.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const art = @import("../internal/art.zig");
const glyph = @import("../internal/glyph.zig");
const Frame = @import("../internal/frame.zig").Frame;

const Art = art.Art;

pub const Shape = enum {
    square,
    tick,
    dot,
    diamond,
    cross,
    chevron,
    plus,
    rise,
    outline,
    bar,
    peak,
    cap,

    pub fn picture(shape: Shape) Art {
        return switch (shape) {
            .square => comptime Art.parse("####\n####\n####\n####"),
            .tick => comptime Art.parse("#\n#\n#\n#\n#\n#"),
            .dot => comptime Art.parse("###\n###\n###"),
            .diamond => art.marker_diamond,
            .cross => art.marker_cross,
            .chevron => art.marker_chevron,
            .plus => art.marker_plus,
            .rise => art.marker_rise,
            .outline => art.marker_outline,
            .bar => art.marker_bar,
            .peak => art.marker_peak,
            .cap => art.marker_cap,
        };
    }

    /// The tone a shape has when nothing else is asked for.
    pub fn tone(shape: Shape) types.Tone {
        return switch (shape) {
            .square, .cap => .paper,
            .tick, .chevron, .bar => .blue,
            .dot, .rise => .red,
            .diamond, .plus, .peak => .green,
            .cross, .outline => .pink,
        };
    }
};

pub const Reading = struct { shape: Shape, tone: types.Tone };

pub const Props = struct {
    shape: Shape,
    tone: ?types.Tone = null,
    regions: types.Regions(Reading) = .{},
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .shape = props.shape, .tone = props.tone orelse props.shape.tone() };
    var frame: Frame(Reading) = .init(src, "Marker", props.regions, reading, opts);
    defer frame.deinit();
    glyph.draw(@src(), props.shape.picture(), theme.tone(reading.tone), .{});
}

test "shapes keep their sizes" {
    try std.testing.expectEqual(4, Shape.square.picture().width);
    try std.testing.expectEqual(6, Shape.tick.picture().height);
    try std.testing.expectEqual(12, Shape.bar.picture().width);
}

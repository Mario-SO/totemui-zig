//! A contact on a scope, told apart by its shape.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const art = @import("../internal/art.zig");
const glyph = @import("../internal/glyph.zig");
const marker = @import("marker.zig");
const Frame = @import("../internal/frame.zig").Frame;

pub const Kind = enum {
    tick,
    chevron,
    cross,
    plus,
    dot,
    diamond,

    pub fn picture(kind: Kind) art.Art {
        return switch (kind) {
            // Two kinds are plain blocks, not the marker of the same name.
            .tick => comptime art.Art.parse("#\n#\n#\n#\n#\n#\n#"),
            .chevron => comptime art.Art.parse(
                \\########
                \\########
                \\########
                \\########
                \\########
                \\########
            ),
            .cross => marker.Shape.cross.picture(),
            .plus => marker.Shape.plus.picture(),
            .dot => marker.Shape.dot.picture(),
            .diamond => marker.Shape.diamond.picture(),
        };
    }

    /// The tone a kind has when nothing else is asked for.
    pub fn tone(kind: Kind) types.Tone {
        return switch (kind) {
            .tick => .blue,
            .chevron, .cross => .pink,
            .plus, .diamond => .green,
            .dot => .red,
        };
    }
};

pub const Reading = struct { kind: Kind, tone: types.Tone };

pub const Props = struct {
    kind: Kind,
    tone: ?types.Tone = null,
    regions: types.Regions(Reading) = .{},
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .kind = props.kind, .tone = props.tone orelse props.kind.tone() };
    var frame: Frame(Reading) = .init(src, "Blip", props.regions, reading, opts);
    defer frame.deinit();
    glyph.draw(@src(), props.kind.picture(), theme.tone(reading.tone), .{});
}

test "blocks have sizes of their own" {
    try std.testing.expectEqual(7, Kind.tick.picture().height);
    try std.testing.expectEqual(8, Kind.chevron.picture().width);
    try std.testing.expectEqual(6, Kind.chevron.picture().height);
}

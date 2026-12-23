//! The key, chord, gamepad button or MIDI message that reaches a control.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const art = @import("../internal/art.zig");
const glyph = @import("../internal/glyph.zig");
const keycap = @import("../internal/keycap.zig");
const label = @import("label.zig");
const part = @import("../internal/part.zig");
const text = @import("../internal/text.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../internal/pixels.zig").Painter;

pub const Input = enum { key, chord, gamepad, midi };

pub const Reading = struct {
    input: Input,
    keys: []const []const u8,
    face: types.Face,
};

pub const Om = struct {
    channel: types.Caption(Reading, label.Props) = .off,
    action: types.Caption(Reading, label.Props) = .off,
};

pub const Props = struct {
    input: Input,
    keys: []const []const u8,
    face: types.Face = .blue,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .input = props.input, .keys = props.keys, .face = props.face };
    var frame: Frame(Reading) = .init(src, "Binding", props.regions, reading, opts);
    defer frame.deinit();
    frame.core.options.gap = 4;

    const lifted: dvui.Options = .{ .padding = .{ .h = 1 } };
    part.caption(@src(), props.om.channel, reading, .muted, lifted);
    switch (props.input) {
        .gamepad => symbol(@src(), props),
        .midi => if (props.keys.len > 0) keycap.draw(@src(), joined(props.keys), props.face, .{}),
        .key, .chord => for (props.keys, 0..) |key, i| {
            const chord = props.input == .chord;
            if (chord and i > 0) text.draw(@src(), "+", .{ .color = theme.tone(.muted) }, .{
                .id_extra = i,
                .padding = .{ .y = 1 },
            });
            // The last key of a chord carries the color; the ones held with it are paper.
            const held = chord and i + 1 < props.keys.len;
            keycap.draw(@src(), key, if (held) null else props.face, .{ .id_extra = i });
        },
    }
    part.caption(@src(), props.om.action, reading, .paper, lifted);
}

fn symbol(src: std.lang.SourceLocation, props: Props) void {
    const picture, const name = switch (props.face) {
        .blue => .{ art.face_cross, "Cross" },
        .green => .{ art.face_triangle, "Triangle" },
        .red => .{ art.face_circle, "Circle" },
        .pink => .{ art.face_square, "Square" },
    };
    const keys = joined(props.keys);
    var wd = glyph.place(src, .{ .w = picture.width, .h = picture.height }, .{
        .role = .image,
        .label = .{ .text = if (keys.len > 0) keys else name },
    });
    var painter: Painter = .init(wd.contentRectScale());
    painter.rect(0, 0, picture.width, picture.height, theme.tone(props.face.tone()));
    painter.art(picture, 0, 0, theme.current().ink);
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();
}

fn joined(keys: []const []const u8) []const u8 {
    if (keys.len == 1) return keys[0];
    return std.mem.join(dvui.currentWindow().arena(), " ", keys) catch "";
}

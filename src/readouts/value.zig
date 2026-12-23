//! A number or a word, set to be read at a glance.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const label = @import("label.zig");
const number = @import("../internal/number.zig");
const part = @import("../internal/part.zig");
const text = @import("../internal/text.zig");
const Frame = @import("../internal/frame.zig").Frame;

pub const Treatment = enum { inverse, plain, accent };
pub const Content = union(enum) {
    number: f64,
    text: []const u8,

    /// The content as it appears. A format applies to numbers only.
    pub fn string(content: Content, format: ?Format) []const u8 {
        return switch (content) {
            .number => |value| number.text(format, value),
            .text => |words| words,
        };
    }
};
pub const Format = number.Format;

pub const Reading = struct {
    value: Content,
    /// The value as it appears.
    text: []const u8,
    treatment: Treatment,
};

pub const Om = struct {
    prefix: types.Caption(Reading, label.Props) = .off,
    unit: types.Caption(Reading, label.Props) = .off,
};

pub const Props = struct {
    value: Content,
    /// How a number reads. Text shows as it is.
    format: ?Format = null,
    /// Null is inverse, unless a parent component has a better default.
    treatment: ?Treatment = null,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{
        .value = props.value,
        .text = props.value.string(props.format),
        .treatment = props.treatment orelse .inverse,
    };
    var frame: Frame(Reading) = .init(src, "Value", props.regions, reading, opts);
    defer frame.deinit();
    frame.core.options.gap = 4;

    const lifted: dvui.Options = .{ .padding = .{ .h = 2 } };
    part.caption(@src(), props.om.prefix, reading, .muted, lifted);
    text.draw(@src(), reading.text, .{
        .line = 11,
        .color = switch (reading.treatment) {
            .inverse => theme.current().ink,
            .plain => theme.tone(.paper),
            .accent => theme.tone(.blue),
        },
        .background = if (reading.treatment == .inverse) theme.tone(.paper) else null,
    }, .{ .padding = .{ .x = 2, .y = 1, .w = 2, .h = 1 } });
    part.caption(@src(), props.om.unit, reading, .muted, lifted);
}

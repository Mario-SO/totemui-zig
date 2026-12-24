//! A label and its value on one line.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const label = @import("label.zig");
const layout = @import("../internal/layout.zig");
const value = @import("value.zig");
const Frame = @import("../internal/frame.zig").Frame;

pub const Reading = struct {
    label: []const u8,
    value: value.Content,
    treatment: value.Treatment,
};

pub const Props = struct {
    label: []const u8,
    value: value.Content,
    treatment: value.Treatment = .inverse,
    /// With `.expand = .horizontal` it also grows.
    min_width: f32 = 144,
    /// The least space between the label and the value.
    gap: f32 = 0,
    regions: types.Regions(Reading) = .{},
};

const height = 15;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) void {
    const reading: Reading = .{ .label = props.label, .value = props.value, .treatment = props.treatment };
    var frame: Frame(Reading) = .init(src, "Chip", props.regions, reading, opts);
    defer frame.deinit();
    const row = layout.row(@src(), .{ .gap = props.gap, .justify = .between }, .{
        .expand = opts.expand,
        .min_size_content = .{ .w = props.min_width, .h = height },
    });
    defer row.deinit();
    label.draw(@src(), .{ .text = props.label, .tone = .muted }, .{});
    value.draw(@src(), .{ .value = props.value, .treatment = props.treatment }, .{ .margin = .{ .y = 1 } });
}

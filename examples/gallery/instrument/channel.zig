//! Three frequencies, what is known about the selected one, and the parameters of its channel.
const std = @import("std");
const totemui = @import("totemui");
const data = @import("data.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

pub const Props = struct {
    treatment: totemui.readouts.value.Treatment = .inverse,
    footer: bool = true,
};

const size: dvui.Size = .{ .w = 296, .h = 112 };

pub fn draw(src: std.lang.SourceLocation, props: Props) void {
    const row = layout.row(src, .{ .gap = 36, .cross = .center, .justify = .center }, .{
        .min_size_content = size,
        .max_size_content = .size(size),
    });
    defer row.deinit();
    {
        const stack = layout.column(@src(), .{ .gap = 3, .cross = .center }, .{ .min_size_content = .width(73) });
        defer stack.deinit();
        totemui.frequencyTag(@src(), .{ .frequency = "134.95", .state = .idle }, .{});
        totemui.frequencyTag(@src(), .{ .frequency = "130.02", .state = .selected }, .{});
        totemui.frequencyTag(@src(), .{ .frequency = "120.10", .state = .live }, .{});
        totemui.callout(@src(), .{
            .lines = .{ .first = "SIG 35", .second = "SNR -7", .third = "DUR 6.9s" },
            .accent = .signal,
        }, .{});
    }
    totemui.status(@src(), .{
        .items = &data.parameters,
        .treatment = props.treatment,
        .om = .{ .footer = if (props.footer) .{ .with = .{
            .rate = .{ .number = 122 },
            .depth = .{ .number = 49 },
        } } else .off },
    }, .{});
}

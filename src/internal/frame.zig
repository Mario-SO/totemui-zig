//! The shell around every component: its regions, and which options go where.
const std = @import("std");
const dvui = @import("dvui");
const layout = @import("layout.zig");
const theme = @import("../theme.zig");
const types = @import("../types.zig");

const Options = dvui.Options;

/// Lays out `above`, `leading`, the component itself, `trailing` and `below`.
///
///     var frame: Frame(Reading) = .init(src, "Label", props.regions, reading, opts);
///     defer frame.deinit();
///
/// The first two regions draw in `init` and the last two in `deinit`. A control should therefore
/// store its final reading in `frame.reading` once it has handled the frame's events.
pub fn Frame(comptime Reading: type) type {
    return struct {
        regions: types.Regions(Reading),
        reading: Reading,
        outer: ?*layout.Flex,
        middle: ?*layout.Flex,
        core: *layout.Flex,

        const Self = @This();

        pub fn init(
            src: std.lang.SourceLocation,
            name: []const u8,
            regions: types.Regions(Reading),
            reading: Reading,
            opts: Options,
        ) Self {
            const named = (Options{ .name = name }).override(opts);
            // Without regions there is nothing to arrange, so the component is its own shell.
            if (!regions.any()) return .{
                .regions = regions,
                .reading = reading,
                .outer = null,
                .middle = null,
                .core = layout.row(src, .{ .cross = .center }, named),
            };

            const gap = theme.current().gap;
            const inner: Options = .{ .expand = opts.expand };
            const outer = layout.column(src, .{ .gap = gap }, named);
            if (regions.above) |region| draw(@src(), region, reading);
            const middle = layout.row(@src(), .{ .gap = gap, .cross = .center }, inner);
            if (regions.leading) |region| draw(@src(), region, reading);
            return .{
                .regions = regions,
                .reading = reading,
                .outer = outer,
                .middle = middle,
                .core = layout.row(@src(), .{ .cross = .center }, inner),
            };
        }

        pub fn deinit(frame: *Self) void {
            frame.core.deinit();
            const middle = frame.middle orelse return;
            if (frame.regions.trailing) |region| draw(@src(), region, frame.reading);
            middle.deinit();
            if (frame.regions.below) |region| draw(@src(), region, frame.reading);
            frame.outer.?.deinit();
        }

        fn draw(src: std.lang.SourceLocation, region: types.Region(Reading), reading: Reading) void {
            const block = layout.column(src, .{}, .{});
            defer block.deinit();
            region.draw(reading);
        }
    };
}

/// The options that place a component. A control gives these to its frame.
pub fn outside(opts: Options) Options {
    return .{
        .id_extra = opts.id_extra,
        .rect = opts.rect,
        .expand = opts.expand,
        .gravity_x = opts.gravity_x,
        .gravity_y = opts.gravity_y,
        .margin = opts.margin,
        .min_size_content = opts.min_size_content,
        .max_size_content = opts.max_size_content,
    };
}

/// The options that identify a control. They go to the part that takes focus and events, so that
/// a tag names something a test can click and `data_out` something you can focus.
pub fn inside(opts: Options, label: []const u8) Options {
    return .{
        .tag = opts.tag,
        .name = opts.name,
        .role = opts.role,
        .label = opts.label orelse .{ .text = label },
        .data_out = opts.data_out,
        .tab_index = opts.tab_index,
    };
}

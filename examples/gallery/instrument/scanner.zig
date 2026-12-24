//! Half a minute of events on four tracks.
const std = @import("std");
const totemui = @import("totemui");
const data = @import("data.zig");

const layout = totemui.kit.layout;

const elapsed = 12;
const span = 30;
const start = -7.8;

pub fn draw(src: std.lang.SourceLocation) void {
    const stack = layout.column(src, .{}, .{});
    defer stack.deinit();
    totemui.eventLanes(@src(), .{
        .tracks = &data.scanner,
        .window = .{ .start = start, .end = start + span },
        .om = .{ .playhead = .{ .with = .{ .at = elapsed } } },
    }, .{});
    totemui.timeAxis(@src(), .{ .elapsed = elapsed, .span = span, .length = 200 }, .{});
}

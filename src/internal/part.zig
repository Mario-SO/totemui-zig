//! Drawing the optional parts of a component.
const std = @import("std");
const dvui = @import("dvui");
const layout = @import("../kit/layout.zig");
const types = @import("../types.zig");
const label = @import("../readouts/label.zig");

/// A caption part: text in the tone that suits the parent, a configured Label, or a region.
/// `opts` applies to the block around it.
pub fn caption(
    src: std.lang.SourceLocation,
    part: anytype,
    reading: anytype,
    tone: types.Tone,
    opts: dvui.Options,
) void {
    if (part == .off) return;
    const block = layout.row(src, .{}, opts);
    defer block.deinit();
    switch (part) {
        .off => unreachable,
        .text => |text| label.draw(@src(), .{ .text = text, .tone = tone }, .{}),
        .with => |props| {
            var toned = props;
            toned.tone = props.tone orelse tone;
            label.draw(@src(), toned, .{});
        },
        .custom => |region| region.draw(reading),
    }
}

/// A caption part with a muted title in front of it. A custom region replaces both.
pub fn titled(
    src: std.lang.SourceLocation,
    title: []const u8,
    part: anytype,
    reading: anytype,
    tone: types.Tone,
) void {
    if (part == .off) return;
    if (part == .custom) return part.custom.draw(reading);
    const row = layout.row(src, .{ .gap = 6, .cross = .center }, .{});
    defer row.deinit();
    label.draw(@src(), .{ .text = title, .tone = .muted }, .{});
    caption(@src(), part, reading, tone, .{});
}

/// The props of a part, or null when there is nothing standard to draw. A custom region draws
/// itself here. `.on` counts as props with every default.
pub fn resolve(part: anytype, reading: anytype) ?@TypeOf(part).Configured {
    if (part == .with) return part.with;
    if (part == .custom) part.custom.draw(reading);
    if (@hasField(@TypeOf(part), "on")) if (part == .on) return .{};
    return null;
}

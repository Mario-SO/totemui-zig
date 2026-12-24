//! Several small controls on one plot, such as the handles of an envelope.
//!
//! The plot is a control that takes the pointer: a drag can then start anywhere and change hands
//! on its way. The small controls lie on top of it and take the keyboard, one at a time.
//!
//!     const plot = layout.row(src, .{}, .{ .min_size_content = size, .role = .group });
//!     defer plot.deinit();
//!     var surface: Control = undefined;
//!     surface.init(@src(), .{ .size = size }, cover(size, opts));
//!     // Handle the pointer, then for each small control:
//!     var handle: Control = undefined;
//!     handle.init(@src(), .{ .size = .{} }, .{ .rect = place, .id_extra = i });
//!     if (i == current) handOver(&surface, &handle);
const std = @import("std");
const dvui = @import("dvui");
const Control = @import("../kit/control.zig").Control;

/// Options of a control that covers a plot. It has no role: the plot is the group, and the small
/// controls are what assistive technology reads. Tab goes to those as well.
pub fn cover(size: dvui.Size, opts: dvui.Options) dvui.Options {
    var covering = opts;
    covering.rect = .{ .w = size.w, .h = size.h };
    covering.role = .none;
    covering.label = null;
    covering.tab_index = 0;
    return covering;
}

/// Give the focus that a press brought to the plot, or that the host gave it, to one of the
/// controls on it. Call it before that control handles its events.
pub fn handOver(surface: *const Control, to: *Control) void {
    if (!surface.focused()) return;
    dvui.focusWidget(to.wd.id, null, null);
    // A press shows no ring, wherever the focus ends up.
    to.state.quiet = surface.state.quiet;
}

/// Tab stops at one of the controls. The others can be reached only from there.
pub fn tabIndex(stop: bool, opts: dvui.Options) ?u16 {
    return if (stop) opts.tab_index else 0;
}

test "the cover leaves names and tab stops to the controls on it" {
    const covering = cover(.{ .w = 20, .h = 10 }, .{ .tag = "grid", .tab_index = 3, .label = .{ .text = "Grid" } });
    try std.testing.expectEqualStrings("grid", covering.tag.?);
    try std.testing.expectEqual(0, covering.tab_index.?);
    try std.testing.expectEqual(null, covering.label);
    try std.testing.expectEqual(3, tabIndex(true, .{ .tab_index = 3 }).?);
    try std.testing.expectEqual(0, tabIndex(false, .{ .tab_index = 3 }).?);
}

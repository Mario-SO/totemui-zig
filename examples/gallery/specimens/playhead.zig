//! Playhead: moves with the playhead that the timeline specimens share.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

pub const State = struct {
    style: totemui.readouts.playhead.Treatment = .checker,
    om: chrome.Parts(struct { now: bool = true }) = .{},
};

const strip_width = 180;

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Style", &state.style);
    chrome.optional(@src(), &state.om);
    const size: dvui.Size = switch (state.style) {
        .checker, .solid => .{ .w = 144, .h = 56 },
        .overlay => .{ .w = 56, .h = 80 },
    };
    const strip = layout.row(@src(), .{}, .{ .min_size_content = .{ .w = strip_width, .h = @max(64, size.h) } });
    defer strip.deinit();
    var painter: totemui.kit.pixels.Painter = .init(strip.wd.contentRectScale());
    painter.rect(0, 0, strip_width, 8, totemui.theme.current().line);
    painter.finish();
    // The middle of the playhead stands on the time.
    const at: f32 = @floatCast(shared.timeline.playhead / 60 * strip_width);
    totemui.playhead(@src(), .{
        .treatment = state.style,
        .om = .{ .now = state.om.show.now },
    }, .{ .rect = .{ .x = @round(at - size.w / 2), .w = size.w, .h = size.h } });
}

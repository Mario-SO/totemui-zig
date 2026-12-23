//! Scope: a few targets under a sweep.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const scope = totemui.readouts.scope;

pub const targets = [_]scope.Blip{
    .{ .id = "01", .point = .{ .x = -30, .y = 28 }, .kind = .plus },
    .{ .id = "02", .point = .{ .x = 19, .y = 15 }, .kind = .tick },
    .{ .id = "03", .point = .{ .x = -24, .y = -7 }, .kind = .diamond },
    .{ .id = "04", .point = .{ .x = 37, .y = -25 }, .kind = .cross },
    .{ .id = "05", .point = .{ .x = 0, .y = -42 }, .kind = .dot },
};

pub const State = struct {
    sweep: enum { scanning, still } = .scanning,
    om: chrome.Parts(struct { tags: bool = false, range: bool = true, caption: bool = false }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Sweep", &state.sweep);
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    totemui.scope(@src(), .{
        .blips = &targets,
        .sweep = switch (state.sweep) {
            .scanning => .scanning,
            .still => .still,
        },
        .clock = &shared.clock,
        .om = .{
            .tags = show.tags,
            .range_grid = if (show.range) .on else .off,
            .caption = if (show.caption) .on else .off,
        },
    }, .{});
}

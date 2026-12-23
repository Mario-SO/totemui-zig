//! IdeaWheel: the wheel on its own, inside a selector without labels.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const directions = @import("../directions.zig");
const Shared = @import("../shared.zig").Shared;

const Selection = enum { fork, expand, reframe, branch, hold, cut, cite, synth };

pub const State = struct {
    om: chrome.Parts(struct { needle: bool = true, caption: bool = true }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    var selection = std.meta.stringToEnum(Selection, shared.wheel) orelse .expand;
    const shown = selection;
    chrome.choices(@src(), "Selection", &selection);
    if (selection != shown) shared.wheel = @tagName(selection);
    chrome.optional(@src(), &state.om);
    _ = totemui.wheelSelector(@src(), .{
        .label = "Idea direction",
        .items = &directions.items,
        .value = &shared.wheel,
        .om = .{ .slots = false, .needle = state.om.show.needle, .caption = state.om.show.caption },
    }, .{ .tag = "specimen-idea-wheel" });
}

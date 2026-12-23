//! Label: a name in a tone.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    tone: totemui.Tone = .paper,
    id: bool = true,
    om: chrome.Parts(struct { rule: bool = false, id: bool = false }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Tone", &state.tone);
    _ = totemui.toggle(@src(), .{ .label = "ID", .checked = &state.id }, .{});
    chrome.optional(@src(), &state.om);
    totemui.label(@src(), .{
        .text = "GAIN",
        .tone = state.tone,
        .om = .{
            .rule = state.om.show.rule,
            .id = if (state.id or state.om.show.id) "01" else null,
        },
    }, .{});
}

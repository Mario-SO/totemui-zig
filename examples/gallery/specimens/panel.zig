//! Panel: a box around the x position that the pad moves.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    title_style: totemui.readouts.panel.TitleStyle = .tab,
    content: bool = true,
    om: chrome.Parts(struct { content: bool = true }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "TitleStyle", &state.title_style);
    _ = totemui.toggle(@src(), .{ .label = "CONTENT", .checked = &state.content }, .{});
    chrome.optional(@src(), &state.om);
    const panel = totemui.panel(@src(), .{
        .title = "PAN",
        .title_style = state.title_style,
        .om = .{ .content = if (state.content and state.om.show.content) .on else .off },
    }, .{ .tag = "specimen-panel" });
    defer panel.deinit();
    if (panel.filled) totemui.value(@src(), .{
        .value = .{ .number = shared.point().x },
        .treatment = .plain,
    }, .{});
}

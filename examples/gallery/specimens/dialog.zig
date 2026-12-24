//! Dialog: opens over the gallery and closes in every way it can.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    tone: totemui.readouts.dialog.Tone = .neutral,
    asking: bool = false,
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Tone", &state.tone);
    const opener = totemui.button(@src(), .{ .action = "OPEN DIALOG" }, .{ .tag = "specimen-dialog" });
    if (opener.clicked != null) state.asking = true;
    const dialog = totemui.dialog(@src(), .{
        .title = "CLEAR THE LOG",
        .open = &state.asking,
        .tone = state.tone,
        .actions = .init(&state.asking, drawActions),
    }, .{}) orelse return;
    defer dialog.deinit();
    totemui.kit.text.draw(@src(), "All 6 entries will be removed.", .{ .color = totemui.theme.tone(.paper), .line = 16 }, .{});
}

fn drawActions(asking: *bool, _: totemui.readouts.dialog.Reading) void {
    const keep = totemui.button(@src(), .{ .action = "KEEP" }, .{});
    const clear = totemui.button(@src(), .{ .action = "CLEAR" }, .{});
    if (keep.clicked != null or clear.clicked != null) asking.* = false;
}

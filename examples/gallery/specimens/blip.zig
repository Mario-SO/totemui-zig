//! Blip: every kind of contact.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct { kind: totemui.readouts.blip.Kind = .tick };

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Kind", &state.kind);
    totemui.blip(@src(), .{ .kind = state.kind }, .{});
}

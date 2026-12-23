//! FaceKeys: four keys, with or without the names of their actions.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

/// The header specimen shows the same ones.
pub const keys = [_]totemui.readouts.face_keys.Key{
    .{ .key = "J", .action = "CONFIRM", .face = .blue },
    .{ .key = "I", .action = "LIVE", .face = .green },
    .{ .key = "L", .action = "EJECT", .face = .red },
    .{ .key = "K", .action = "PIN", .face = .pink },
};

pub const State = struct { layout: totemui.readouts.face_keys.Layout = .legend };

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Style", &state.layout);
    totemui.faceKeys(@src(), .{
        .title = "TOTEMUI",
        .keys = &keys,
        .layout = state.layout,
        .width = null,
    }, .{ .tag = "specimen-face-keys", .expand = .horizontal });
}

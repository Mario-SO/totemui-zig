//! Alert: one message for each level.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    level: totemui.LogLevel = .info,
    om: chrome.Parts(struct { dismiss: bool = false }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Level", &state.level);
    chrome.optional(@src(), &state.om);
    const title, const content = switch (state.level) {
        .info => .{ "CAPTURE ARMED", "Waiting for a signal above the squelch." },
        .good => .{ "LINK UP", "Both channels locked." },
        .warn => .{ "WEAK SYNC", "Signal is 4 dB above the noise floor." },
        .@"error" => .{ "CRC MISMATCH", "Packet 12 was dropped." },
    };
    const result = totemui.alert(@src(), .{
        .title = title,
        .level = state.level,
        .content = .{ .text = content },
        .dismissible = state.om.show.dismiss,
    }, .{ .tag = "specimen-alert", .expand = .horizontal });
    if (result.dismissed != null) state.om.show = .{};
}

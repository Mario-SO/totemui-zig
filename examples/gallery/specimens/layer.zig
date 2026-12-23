//! Layer: one depth of a parallax field, for decoration or for a control.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    depth: enum { back, flat, front } = .front,
    role: enum { decorative, interactive } = .interactive,
    gain: f64 = 70,
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.choices(@src(), "Depth", &state.depth);
    chrome.choices(@src(), "Role", &state.role);
    {
        const field = totemui.parallax(@src(), .{ .clock = &shared.clock }, .{
            .min_size_content = .{ .w = 200, .h = 68 },
            .padding = .all(10),
        });
        defer field.deinit();
        const layer = totemui.layer(@src(), .{
            .depth = switch (state.depth) {
                .back => -1,
                .flat => 0,
                .front => 1,
            },
            .interactive = state.role == .interactive,
        }, .{});
        defer layer.deinit();
        switch (state.role) {
            .decorative => totemui.label(@src(), .{ .text = "MARK", .tone = .pink }, .{}),
            .interactive => _ = totemui.fader(@src(), .{
                .label = "GAIN",
                .value = &state.gain,
                .om = .{ .label = .on, .value = .{ .with = .{ .om = .{ .unit = .{ .text = "%" } } } } },
            }, .{ .label = .{ .text = "Helper layer gain" } }),
        }
    }
    chrome.remark(@src(), "Decorative layers ignore the pointer. Interactive layers keep the wrapped fader usable.");
    if (chrome.link(@src(), .{ .text = "Open parallax trial", .current = true, .underlined = true }, .{})) shared.open = .parallax;
}

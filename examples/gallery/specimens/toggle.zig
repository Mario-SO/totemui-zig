//! Switch: on or off, shared with the state lamp's specimen.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    om: chrome.Parts(struct {
        label: bool = false,
        binding: bool = false,
        state: bool = false,
        activity: bool = false,
        effect: bool = false,
        last: bool = false,
    }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    var position: enum { on, off } = if (shared.active) .on else .off;
    chrome.choices(@src(), "Position", &position);
    shared.active = position == .on;
    chrome.signal(@src(), &state.disabled, &state.om);

    const show = state.om.show;
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    _ = totemui.toggle(@src(), .{
        .label = "MONITOR",
        .checked = &shared.active,
        .disabled = state.disabled,
        .om = .{
            .label = if (show.label) .on else .off,
            .binding = if (show.binding) .{ .with = .{ .input = .key, .keys = &.{"K"}, .face = .green } } else .off,
            .state = if (show.state) .on else .off,
            .activity = if (show.activity) .{ .with = .{ .state = if (shared.active) .live else .offline } } else .off,
            .effect = if (show.effect) .{ .text = "CHANNEL" } else .off,
            .last_change = if (show.last) .{ .with = .{ .value = .{ .elapsed = 0 } } } else .off,
        },
    }, .{ .tag = "specimen-switch" });
}

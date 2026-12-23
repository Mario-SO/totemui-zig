//! Button: a command, and how often it fired.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    fires: f64 = 0,
    om: chrome.Parts(struct {
        binding: bool = false,
        id: bool = false,
        activity: bool = false,
        target: bool = false,
        count: bool = false,
        last: bool = false,
    }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    const show = state.om.show;
    {
        const specimen = chrome.specimen(@src());
        defer specimen.deinit();
        const result = totemui.button(@src(), .{
            .action = "TRIGGER",
            .disabled = state.disabled,
            .om = .{
                .binding = if (show.binding) .{ .with = .{ .input = .key, .keys = &.{"K"}, .face = .green } } else .off,
                .id = if (show.id) .{ .text = "01" } else .off,
                .activity = if (show.activity) .{ .with = .{ .state = .held } } else .off,
                .target = if (show.target) .{ .text = "KICK" } else .off,
                .count = if (show.count) .{ .value = state.fires } else .off,
                .last_trigger = if (show.last) .{ .with = .{ .value = .{ .elapsed = 0 } } } else .off,
            },
        }, .{ .tag = "specimen-button" });
        if (result.clicked != null) state.fires += 1;
    }
    chrome.note(@src(), chrome.print("FIRES {d}", .{state.fires}));
}

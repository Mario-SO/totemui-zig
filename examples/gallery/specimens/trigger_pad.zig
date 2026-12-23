//! TriggerPad: each strike counts in the counter specimen.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    om: chrome.Parts(struct {
        binding: bool = false,
        pressure: bool = false,
        hold: bool = false,
        repeat: bool = false,
    }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    const show = state.om.show;
    {
        const specimen = chrome.specimen(@src());
        defer specimen.deinit();
        const result = totemui.triggerPad(@src(), .{
            .action = "HIT",
            .shortcut = "K",
            .disabled = state.disabled,
            .om = .{
                .binding = if (show.binding) .{ .with = .{ .input = .key, .keys = &.{"K"}, .face = .green } } else .off,
                .pressure = if (show.pressure) .{ .value = 0.7 } else .off,
                .hold = if (show.hold) .{ .value = 0.4 } else .off,
                .repeat = if (show.repeat) .{ .value = 4 } else .off,
            },
        }, .{ .tag = "specimen-trigger-pad" });
        if (result.hit != null) {
            shared.count.hits += 1;
            shared.count.used = @min(1000, shared.count.used + 1);
        }
    }
    chrome.note(@src(), chrome.print("HITS {d}", .{shared.count.hits}));
}

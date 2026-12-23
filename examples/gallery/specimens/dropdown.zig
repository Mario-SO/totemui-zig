//! Dropdown: a sample rate.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    disabled: bool = false,
    rate: []const u8 = "48 KHZ",
    om: chrome.Parts(struct { label: bool = false }) = .{},
};

const rates = [_]totemui.signals.dropdown.Option{
    .{ .id = "44.1 KHZ", .label = "44.1 KHZ" },
    .{ .id = "48 KHZ", .label = "48 KHZ" },
    .{ .id = "88.2 KHZ", .label = "88.2 KHZ" },
    .{ .id = "96 KHZ", .label = "96 KHZ" },
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    _ = totemui.dropdown(@src(), .{
        .label = "RATE",
        .value = &state.rate,
        .options = &rates,
        .disabled = state.disabled,
        .om = .{ .label = if (state.om.show.label) .on else .off },
    }, .{ .tag = "specimen-dropdown" });
}

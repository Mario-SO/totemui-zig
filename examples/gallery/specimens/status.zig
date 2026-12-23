//! Status: three parameters and the pace of their stream.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const parameters = [_]totemui.readouts.status.Item{
    .{ .label = "GAIN", .value = .{ .text = "0.72" } },
    .{ .label = "BIAS", .value = .{ .text = "-0.1" } },
    .{ .label = "GATE", .value = .{ .text = "ON" } },
};

pub const State = struct {
    treatment: totemui.readouts.value.Treatment = .inverse,
    om: chrome.Parts(struct { footer: bool = true }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Values", &state.treatment);
    chrome.optional(@src(), &state.om);
    totemui.status(@src(), .{
        .items = &parameters,
        .treatment = state.treatment,
        .om = .{ .footer = if (state.om.show.footer) .{ .with = .{
            .rate = .{ .number = 122 },
            .depth = .{ .number = 49 },
        } } else .off },
    }, .{ .tag = "specimen-status" });
}

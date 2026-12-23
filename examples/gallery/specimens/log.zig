//! Log: what a decoder said, with more of it than fits.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const entries = [_]totemui.readouts.log.Entry{
    .{ .id = 1, .time = .{ .seconds = 0 }, .source = "RX", .text = "LINK UP", .level = .good },
    .{ .id = 2, .time = .{ .seconds = 4 }, .source = "RX", .text = "BURST 433.920" },
    .{ .id = 3, .time = .{ .seconds = 9 }, .source = "DEC", .text = "WEAK SYNC", .level = .warn },
    .{ .id = 4, .time = .{ .seconds = 11 }, .source = "DEC", .text = "CRC MISMATCH", .level = .@"error" },
    .{ .id = 5, .time = .{ .seconds = 14 }, .source = "RX", .text = "BURST 434.150" },
    .{ .id = 6, .time = .{ .seconds = 15 }, .source = "DEC", .text = "PACKET OK", .level = .good },
};

pub const State = struct {
    detail: enum { full, bare } = .full,
    om: chrome.Parts(struct { time: bool = true, level: bool = true, source: bool = true }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Detail", &state.detail);
    chrome.optional(@src(), &state.om);
    const show = state.om.show;
    const full = state.detail == .full;
    totemui.log(@src(), .{
        .label = "Decoder log",
        .entries = &entries,
        .lines = 5,
        .width = 260,
        .om = .{
            .time = full and show.time,
            .level = full and show.level,
            .source = full and show.source,
        },
    }, .{ .tag = "specimen-log", .expand = .horizontal });
}

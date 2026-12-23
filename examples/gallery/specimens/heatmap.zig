//! Heatmap: a week of traffic by the hour.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    tone: totemui.Face = .blue,
    om: chrome.Parts(struct { labels: bool = true, key: bool = false }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Tone", &state.tone);
    chrome.optional(@src(), &state.om);
    totemui.heatmap(@src(), .{
        .label = "Traffic by hour",
        .rows = &rows,
        .columns = &hours,
        .tone = state.tone,
        .cell = 18,
        .om = .{ .labels = state.om.show.labels, .columns = 2, .key = state.om.show.key },
    }, .{});
}

const hours = [_][]const u8{ "00", "02", "04", "06", "08", "10", "12", "14", "16", "18", "20", "22" };
const days = [_][]const u8{ "MON", "TUE", "WED", "THU", "FRI" };

const rows = rows: {
    var week: [days.len]totemui.readouts.heatmap.Row = undefined;
    for (&week, days, 0..) |*row, name, day| row.* = .{ .id = name, .label = name, .values = &traffic(day) };
    const final = week;
    break :rows final;
};

fn traffic(comptime day: f64) [hours.len]f64 {
    @setEvalBranchQuota(10_000);
    var levels: [hours.len]f64 = undefined;
    for (&levels, 0..) |*level, i| {
        const hour: f64 = i;
        level.* = @floor(0.5 + @max(0, 96 * @sin((hour - 1.5) / 3.4) - day * 7 + 14 * @sin(hour * 3 + day * 5)));
    }
    return levels;
}

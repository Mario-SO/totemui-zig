//! Table: the targets that the scope tracks. The weakest one is red.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const columns = [_]totemui.readouts.table.Column{
    .{ .id = "id", .label = "TRK" },
    .{ .id = "kind", .label = "KIND" },
    .{ .id = "x", .label = "X", .@"align" = .end },
    .{ .id = "y", .label = "Y", .@"align" = .end },
    .{ .id = "value", .label = "SNR", .@"align" = .end },
};

const rows = [_]totemui.readouts.table.Row{
    target("01", "PLUS", -30, 28, 68),
    target("02", "TICK", 19, 15, 85),
    target("03", "DIAMOND", -24, -7, 52),
    target("04", "CROSS", 37, -25, 49),
    target("05", "DOT", 0, -42, 77),
};

fn target(comptime id: []const u8, comptime kind: []const u8, x: f64, y: f64, snr: f64) totemui.readouts.table.Row {
    return .{
        .id = id,
        .cells = &.{ .{ .text = id }, .{ .text = kind }, .{ .number = x }, .{ .number = y }, .{ .number = snr } },
        .tone = if (snr < 50) .red else null,
    };
}

pub const State = struct {
    rows: enum { selectable, static } = .selectable,
    track: []const u8 = "02",
    om: chrome.Parts(struct { header: bool = true, rules: bool = false }) = .{},
};

pub fn draw(state: *State, _: *Shared) void {
    chrome.choices(@src(), "Rows", &state.rows);
    chrome.optional(@src(), &state.om);
    _ = totemui.table(@src(), .{
        .label = "Targets",
        .columns = &columns,
        .rows = &rows,
        .selected = if (state.rows == .selectable) .{ .choice = &state.track } else .none,
        .om = .{ .header = state.om.show.header, .rules = state.om.show.rules },
    }, .{ .tag = "specimen-table" });
}

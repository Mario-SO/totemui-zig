//! StepGrid: three tracks that follow the shared playhead.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const count = 16;
/// Room for sixteen cells and their labels.
const comfortable = 320;

pub const State = struct {
    disabled: bool = false,
    om: chrome.Parts(struct { labels: bool = true, lamps: bool = true, playhead: bool = false }) = .{},
    beat: [tracks.len][count]bool = .{
        steps("1000100010001010"),
        steps("0000100000001000"),
        steps("1010101110101011"),
    },
};

const tracks = [_]totemui.signals.step_grid.Track{
    .{ .id = "kick", .label = "KCK", .name = "KICK", .tone = .red },
    .{ .id = "snare", .label = "SNR", .name = "SNARE", .tone = .pink },
    .{ .id = "hat", .label = "HAT", .tone = .blue },
};

pub fn draw(state: *State, shared: *Shared) void {
    chrome.signal(@src(), &state.disabled, &state.om);
    const show = state.om.show;
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    const playhead: usize = @intFromFloat(@max(0, @floor(shared.timeline.playhead)));
    _ = totemui.stepGrid(@src(), .{
        .label = "Pattern",
        .tracks = &tracks,
        .value = &.{ &state.beat[0], &state.beat[1], &state.beat[2] },
        .cell = if (totemui.dvui.parentGet().data().contentRect().w < comfortable) 14 else 18,
        .step = playhead % count,
        .disabled = state.disabled,
        .om = .{ .labels = show.labels, .lamps = show.lamps, .playhead = show.playhead },
    }, .{ .tag = "specimen-steps" });
}

fn steps(comptime text: *const [count]u8) [count]bool {
    var row: [count]bool = undefined;
    for (&row, text) |*on, character| on.* = character == '1';
    return row;
}

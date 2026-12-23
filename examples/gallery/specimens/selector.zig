//! Selector: one of a few sources.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const Option = totemui.signals.selector.Option;

const letters = [_]Option{ .{ .id = "A", .label = "A" }, .{ .id = "B", .label = "B" }, .{ .id = "C", .label = "C" } };
const sources = [_]Option{
    .{ .id = "A", .code = "A", .label = "PAD" },
    .{ .id = "B", .code = "B", .label = "MIC" },
    .{ .id = "C", .code = "C", .label = "AUX" },
};

pub const State = struct {
    choice: []const u8 = "A",
    disabled: bool = false,
    om: chrome.Parts(struct {
        label: bool = false,
        bindings: bool = false,
        mode: bool = false,
        description: bool = false,
        preview: bool = false,
        previous: bool = false,
        trend: bool = false,
    }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    _ = totemui.selector(@src(), .{ .label = "Choice", .options = &letters, .value = &state.choice }, .{});
    chrome.signal(@src(), &state.disabled, &state.om);

    const show = state.om.show;
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    _ = totemui.selector(@src(), .{
        .label = "SOURCE",
        .options = &sources,
        .value = &state.choice,
        .disabled = state.disabled,
        .om = .{
            .label = if (show.label) .on else .off,
            .bindings = if (show.bindings) &.{.{ .input = .key, .keys = &.{"J"} }} else &.{},
            .mode = if (show.mode) .{ .text = "PAD" } else .off,
            .description = if (show.description) .on else .off,
            .preview = if (show.preview) .{ .with = .{ .value = .{ .text = state.choice } } } else .off,
            .previous = if (show.previous) .{ .text = "A" } else .off,
            .trend = if (show.trend) .{ .with = .{ .samples = &shared.level.samples } } else .off,
        },
    }, .{ .tag = "specimen-selector" });
}

//! OptionRow: a row that is selected or not.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    selected: bool = true,
    disabled: bool = false,
    confidence_zero: bool = false,
    om: chrome.Parts(struct {
        binding: bool = false,
        metadata: bool = false,
        confidence: bool = false,
        preview: bool = false,
    }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    var selection: enum { selected, unselected } = if (state.selected) .selected else .unselected;
    chrome.choices(@src(), "Selection", &selection);
    state.selected = selection == .selected;
    chrome.signal(@src(), &state.disabled, &state.om);
    const show = state.om.show;
    if (show.confidence) _ = totemui.toggle(@src(), .{ .label = "CONFIDENCE 0", .checked = &state.confidence_zero }, .{});
    {
        const specimen = chrome.specimen(@src());
        defer specimen.deinit();
        _ = totemui.optionRow(@src(), .{
            .name = "KICK 03",
            .selected = &state.selected,
            .disabled = state.disabled,
            .om = .{
                .binding = if (show.binding) .{ .with = .{ .input = .key, .keys = &.{"K"}, .face = .green } } else .off,
                .metadata = if (show.metadata) .{ .with = .{ .label = "LANE", .value = "08" } } else .off,
                .confidence = if (show.confidence) .{ .value = if (state.confidence_zero) 0 else 82 } else .off,
                .preview = if (show.preview) .{ .with = .{ .samples = &shared.level.samples } } else .off,
            },
            .regions = .{ .trailing = .plain(drawKind) },
        }, .{ .tag = "specimen-option-row" });
    }
    chrome.note(@src(), if (state.selected) "SELECTED" else "UNSELECTED");
}

fn drawKind(_: totemui.signals.option_row.Reading) void {
    totemui.label(@src(), .{ .text = "ROW", .tone = .muted }, .{});
}

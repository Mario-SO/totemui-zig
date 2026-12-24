//! XYPad: moves the point that the grid and the trail show.
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

pub const State = struct {
    plot: bool = false,
    solid: bool = false,
    trail: bool = false,
    disabled: bool = false,
    om: chrome.Parts(struct {
        axis: bool = false,
        grid: bool = false,
        coordinates: bool = false,
        trail: bool = false,
        binding: bool = false,
    }) = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    {
        const row = chrome.wrapping(@src(), 6);
        defer row.deinit();
        _ = totemui.toggle(@src(), .{ .label = "GRID", .checked = &state.plot }, .{});
        _ = totemui.toggle(@src(), .{ .label = "SOLID", .checked = &state.solid }, .{});
    }
    chrome.signal(@src(), &state.disabled, &state.om);
    const show = state.om.show;
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    var point = shared.point();
    const result = totemui.xyPad(@src(), .{
        .label = "Position",
        .value = &point,
        .x_label = "X PAN",
        .y_label = "Y TILT",
        .disabled = state.disabled,
        .om = .{
            .axis_labels = if (show.axis or state.plot) .on else .off,
            .grid = if (show.grid or state.plot) .on else .off,
            .coordinates = if (show.coordinates) .on else .off,
            .trail = if (show.trail or state.trail) .{ .with = .{
                .points = &shared.points,
                .path = if (state.solid) .solid else .fading,
            } } else .off,
            .binding = if (show.binding) .{ .with = .{ .input = .midi, .keys = &.{"CC 07"} } } else .off,
        },
    }, .{ .tag = "specimen-pad" });
    if (result.changed) shared.move(point);
    _ = totemui.optionRow(@src(), .{
        .name = "MOVEMENT TRAIL",
        .selected = &state.trail,
        .om = .{ .preview = .{ .custom = .plain(drawPreview) } },
    }, .{});
}

fn drawPreview(_: totemui.signals.option_row.Reading) void {
    totemui.kit.text.draw(@src(), "TRAIL", .{ .color = totemui.theme.tone(.paper) }, .{});
}

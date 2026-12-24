//! Fader: the gain that the meter, sparkline, value and delta specimens show.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const Shared = @import("../shared.zig").Shared;

const layout = totemui.kit.layout;

const Details = struct {
    label: bool = true,
    value: bool = true,
    scale: bool = true,
    meter: bool = true,
    peak: bool = true,
    history: bool = true,
    binding: bool = true,
    custom: bool = true,
};

const Preset = struct { label: []const u8, details: Details };

const presets = [_]Preset{
    .{ .label = "Minimal", .details = .{
        .label = false,
        .value = false,
        .scale = false,
        .meter = false,
        .peak = false,
        .history = false,
        .binding = false,
        .custom = false,
    } },
    .{ .label = "Standard", .details = .{ .meter = false, .peak = false, .binding = false, .custom = false } },
    .{ .label = "Maximal", .details = .{} },
};

const densities = densities: {
    var options: [presets.len]totemui.signals.selector.Option = undefined;
    for (&options, presets) |*option, preset| option.* = .{ .id = preset.label, .label = preset.label };
    const final = options;
    break :densities final;
};

pub const State = struct {
    disabled: bool = false,
    orientation: totemui.Orientation = .horizontal,
    details: Details = .{},
};

pub fn draw(state: *State, shared: *Shared) void {
    {
        const row = chrome.wrapping(@src(), 6);
        defer row.deinit();
        chrome.choicesInRow(@src(), "Orientation", &state.orientation);
        drawDensity(state);
    }
    chrome.disabled(@src(), &state.disabled);
    {
        const options = chrome.wrapping(@src(), 0);
        defer options.deinit();
        inline for (comptime @typeInfo(Details).@"struct".field_names, 0..) |name, i| {
            _ = totemui.optionRow(@src(), .{
                .name = comptime chrome.capitals(name),
                .selected = &@field(state.details, name),
                .width = 96,
            }, .{ .id_extra = i });
        }
    }
    drawGain(state, shared);
    _ = totemui.fader(@src(), .{
        .label = "OUTPUT",
        .value = &shared.level.output,
        .om = .{ .label = .on, .value = .{ .with = .{ .om = .{ .unit = .{ .text = "%" } } } } },
    }, .{ .tag = "specimen-output" });
}

/// The preset that matches the details, or none of them after a change by hand.
fn drawDensity(state: *State) void {
    var id: []const u8 = "";
    for (presets) |preset| if (std.meta.eql(preset.details, state.details)) {
        id = preset.label;
    };
    const result = totemui.selector(@src(), .{ .label = "Density", .value = &id, .options = &densities }, .{});
    if (result.changed) for (presets) |preset| if (std.mem.eql(u8, preset.label, id)) {
        state.details = preset.details;
    };
}

fn drawGain(state: *State, shared: *Shared) void {
    const show = state.details;
    const specimen = chrome.specimen(@src());
    defer specimen.deinit();
    const result = totemui.fader(@src(), .{
        .label = "GAIN",
        .value = &shared.level.gain,
        .orientation = state.orientation,
        .disabled = state.disabled,
        .om = .{
            .label = if (show.label) .on else .off,
            .value = if (show.value) .{ .with = .{ .om = .{ .unit = .{ .text = "%" } } } } else .off,
            .scale = if (show.scale) .on else .off,
            .history = if (show.history) .{ .with = .{ .samples = &shared.level.samples } } else .off,
            .binding = if (show.binding) .{ .with = .{
                .input = .key,
                .keys = if (state.orientation == .horizontal) &.{ "←", "→" } else &.{ "↓", "↑" },
            } } else .off,
            .meter = if (show.meter) .{ .with = .{
                .value = shared.level.output,
                .om = .{ .threshold = 85, .peak = 90 },
            } } else .off,
            .peak = if (show.peak) .{ .value = 90 } else .off,
        },
        .regions = .{ .below = if (show.custom) .init(shared, drawDifference) else null },
    }, .{ .tag = "specimen-fader" });
    if (result.changed) shared.level.record();
}

fn drawDifference(shared: *Shared, reading: totemui.signals.fader.Reading) void {
    const row = layout.row(@src(), .{ .gap = 4, .cross = .center }, .{});
    defer row.deinit();
    totemui.label(@src(), .{ .text = "OUT", .tone = .green }, .{});
    totemui.delta(@src(), .{ .baseline = shared.level.output, .current = reading.value, .om = .{ .current = .on } }, .{});
    totemui.label(@src(), .{ .text = "PP", .tone = .muted }, .{});
}

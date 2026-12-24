//! Every specimen of the catalog, in the order of totemui-react.
//!
//! A specimen file has `State`, a struct with defaults, and `draw(state, shared)`. The registry
//! stores the states, so a reset is an assignment.
const std = @import("std");
const shared_state = @import("shared.zig");

const Shared = shared_state.Shared;

pub const Stream = enum { signal, readout, helper };
pub const Span = enum { one, two, full };

pub const Entry = struct {
    id: [:0]const u8,
    /// The name in this library's gallery, equal to the React export.
    name: []const u8,
    code: []const u8,
    stream: Stream,
    span: Span = .one,
    /// Shared state that a reset of this specimen also restores.
    linked: ?shared_state.Group = null,
    Specimen: type,
};

pub const entries = [_]Entry{
    .{ .id = "btn", .name = "Button", .code = "BTN", .stream = .signal, .Specimen = @import("specimens/button.zig") },
    .{ .id = "switch", .name = "Switch", .code = "SWITCH", .stream = .signal, .linked = .toggle, .Specimen = @import("specimens/toggle.zig") },
    .{ .id = "fader", .name = "Fader", .code = "FADER", .stream = .signal, .span = .full, .linked = .level, .Specimen = @import("specimens/fader.zig") },
    .{ .id = "enc", .name = "Encoder", .code = "ENC", .stream = .signal, .Specimen = @import("specimens/encoder.zig") },
    .{ .id = "pad", .name = "XYPad", .code = "PAD", .stream = .signal, .linked = .spatial, .Specimen = @import("specimens/xy_pad.zig") },
    .{ .id = "input", .name = "TextInput", .code = "INPUT", .stream = .signal, .span = .two, .linked = .text, .Specimen = @import("specimens/text_input.zig") },
    .{ .id = "sel", .name = "Selector", .code = "SEL", .stream = .signal, .span = .two, .Specimen = @import("specimens/selector.zig") },
    .{ .id = "trig", .name = "TriggerPad", .code = "TRIG", .stream = .signal, .linked = .count, .Specimen = @import("specimens/trigger_pad.zig") },
    .{ .id = "step", .name = "Stepper", .code = "STEP", .stream = .signal, .linked = .count, .Specimen = @import("specimens/stepper.zig") },
    .{ .id = "opt", .name = "OptionRow", .code = "OPT", .stream = .signal, .Specimen = @import("specimens/option_row.zig") },
    .{ .id = "scrub", .name = "Scrubber", .code = "SCRUB", .stream = .signal, .linked = .timeline, .Specimen = @import("specimens/scrubber.zig") },
    .{ .id = "range", .name = "RangeSelector", .code = "RANGE", .stream = .signal, .linked = .timeline, .Specimen = @import("specimens/range_selector.zig") },
    .{ .id = "trans", .name = "Transport", .code = "TRANS", .stream = .signal, .linked = .timeline, .Specimen = @import("specimens/transport.zig") },
    .{ .id = "steps", .name = "StepGrid", .code = "STEPS", .stream = .signal, .span = .two, .Specimen = @import("specimens/step_grid.zig") },
    .{ .id = "wsel", .name = "WheelSelector", .code = "WSEL", .stream = .signal, .span = .two, .linked = .wheel, .Specimen = @import("specimens/wheel_selector.zig") },
    .{ .id = "drop", .name = "Dropdown", .code = "DROP", .stream = .signal, .Specimen = @import("specimens/dropdown.zig") },
    .{ .id = "tabs", .name = "Tabs", .code = "TABS", .stream = .signal, .span = .two, .Specimen = @import("specimens/tabs.zig") },
    .{ .id = "tree", .name = "Tree", .code = "TREE", .stream = .signal, .Specimen = @import("specimens/tree.zig") },
    .{ .id = "env", .name = "Envelope", .code = "ENV", .stream = .signal, .Specimen = @import("specimens/envelope.zig") },
    .{ .id = "cmd", .name = "CommandMenu", .code = "CMD", .stream = .signal, .span = .two, .Specimen = @import("specimens/command_menu.zig") },
    .{ .id = "piano", .name = "Piano", .code = "PIANO", .stream = .signal, .span = .two, .Specimen = @import("specimens/piano.zig") },
    .{ .id = "label", .name = "Label", .code = "LABEL", .stream = .readout, .Specimen = @import("specimens/label.zig") },
    .{ .id = "bind", .name = "Binding", .code = "BIND", .stream = .readout, .Specimen = @import("specimens/binding.zig") },
    .{ .id = "value", .name = "Value", .code = "VALUE", .stream = .readout, .linked = .level, .Specimen = @import("specimens/value.zig") },
    .{ .id = "time", .name = "Time", .code = "TIME", .stream = .readout, .linked = .timeline, .Specimen = @import("specimens/time.zig") },
    .{ .id = "lamp", .name = "StateLamp", .code = "LAMP", .stream = .readout, .linked = .toggle, .Specimen = @import("specimens/state_lamp.zig") },
    .{ .id = "scale", .name = "Scale", .code = "SCALE", .stream = .readout, .Specimen = @import("specimens/scale.zig") },
    .{ .id = "grid", .name = "Grid", .code = "GRID", .stream = .readout, .linked = .spatial, .Specimen = @import("specimens/grid.zig") },
    .{ .id = "meter", .name = "Meter", .code = "METER", .stream = .readout, .linked = .level, .Specimen = @import("specimens/meter.zig") },
    .{ .id = "spark", .name = "Sparkline", .code = "SPARK", .stream = .readout, .linked = .level, .Specimen = @import("specimens/sparkline.zig") },
    .{ .id = "trail", .name = "MovementTrail", .code = "TRAIL", .stream = .readout, .linked = .spatial, .Specimen = @import("specimens/movement_trail.zig") },
    .{ .id = "count", .name = "Counter", .code = "COUNT", .stream = .readout, .linked = .count, .Specimen = @import("specimens/counter.zig") },
    .{ .id = "delta", .name = "Delta", .code = "DELTA", .stream = .readout, .linked = .level, .Specimen = @import("specimens/delta.zig") },
    .{ .id = "panel", .name = "Panel", .code = "PANEL", .stream = .readout, .Specimen = @import("specimens/panel.zig") },
    .{ .id = "head", .name = "Header", .code = "HEAD", .stream = .readout, .span = .two, .Specimen = @import("specimens/header.zig") },
    .{ .id = "stat", .name = "Status", .code = "STAT", .stream = .readout, .Specimen = @import("specimens/status.zig") },
    .{ .id = "chip", .name = "Chip", .code = "CHIP", .stream = .readout, .Specimen = @import("specimens/chip.zig") },
    .{ .id = "ftag", .name = "FrequencyTag", .code = "FTAG", .stream = .readout, .Specimen = @import("specimens/frequency_tag.zig") },
    .{ .id = "mark", .name = "Marker", .code = "MARK", .stream = .readout, .Specimen = @import("specimens/marker.zig") },
    .{ .id = "lane", .name = "EventLanes", .code = "LANE", .stream = .readout, .linked = .timeline, .Specimen = @import("specimens/event_lanes.zig") },
    .{ .id = "play", .name = "Playhead", .code = "PLAY", .stream = .readout, .linked = .timeline, .Specimen = @import("specimens/playhead.zig") },
    .{ .id = "axis", .name = "TimeAxis", .code = "AXIS", .stream = .readout, .linked = .timeline, .Specimen = @import("specimens/time_axis.zig") },
    .{ .id = "call", .name = "Callout", .code = "CALL", .stream = .readout, .Specimen = @import("specimens/callout.zig") },
    .{ .id = "live", .name = "Live", .code = "LIVE", .stream = .readout, .linked = .timeline, .Specimen = @import("specimens/live.zig") },
    .{ .id = "wslot", .name = "WheelSlot", .code = "WSLOT", .stream = .readout, .linked = .wheel, .Specimen = @import("specimens/wheel_slot.zig") },
    .{ .id = "wheel", .name = "IdeaWheel", .code = "WHEEL", .stream = .readout, .linked = .wheel, .Specimen = @import("specimens/idea_wheel.zig") },
    .{ .id = "face", .name = "FaceKeys", .code = "FACE", .stream = .readout, .span = .two, .Specimen = @import("specimens/face_keys.zig") },
    .{ .id = "scope", .name = "Scope", .code = "SCOPE", .stream = .readout, .Specimen = @import("specimens/scope.zig") },
    .{ .id = "globe", .name = "Globe", .code = "GLOBE", .stream = .readout, .span = .two, .Specimen = @import("specimens/globe.zig") },
    .{ .id = "dtag", .name = "DataTag", .code = "DTAG", .stream = .readout, .Specimen = @import("specimens/data_tag.zig") },
    .{ .id = "blip", .name = "Blip", .code = "BLIP", .stream = .readout, .Specimen = @import("specimens/blip.zig") },
    .{ .id = "ctrl", .name = "Controls", .code = "CTRL", .stream = .readout, .span = .full, .Specimen = @import("specimens/controls.zig") },
    .{ .id = "chat", .name = "ChatOutput", .code = "CHAT", .stream = .readout, .span = .full, .Specimen = @import("specimens/chat_output.zig") },
    .{ .id = "spec", .name = "Spectrum", .code = "SPEC", .stream = .readout, .Specimen = @import("specimens/spectrum.zig") },
    .{ .id = "log", .name = "Log", .code = "LOG", .stream = .readout, .span = .two, .Specimen = @import("specimens/log.zig") },
    .{ .id = "table", .name = "Table", .code = "TABLE", .stream = .readout, .span = .two, .Specimen = @import("specimens/table.zig") },
    .{ .id = "chart", .name = "Chart", .code = "CHART", .stream = .readout, .span = .two, .Specimen = @import("specimens/chart.zig") },
    .{ .id = "wave", .name = "Waveform", .code = "WAVE", .stream = .readout, .span = .two, .Specimen = @import("specimens/waveform.zig") },
    .{ .id = "heat", .name = "Heatmap", .code = "HEAT", .stream = .readout, .span = .two, .Specimen = @import("specimens/heatmap.zig") },
    .{ .id = "alert", .name = "Alert", .code = "ALERT", .stream = .readout, .span = .two, .Specimen = @import("specimens/alert.zig") },
    .{ .id = "dlg", .name = "Dialog", .code = "DLG", .stream = .readout, .Specimen = @import("specimens/dialog.zig") },
    .{ .id = "pctx", .name = "ParallaxContext", .code = "PCTX", .stream = .helper, .span = .two, .Specimen = @import("specimens/parallax.zig") },
    .{ .id = "layer", .name = "Layer", .code = "LAYER", .stream = .helper, .span = .two, .Specimen = @import("specimens/layer.zig") },
    .{ .id = "keys", .name = "useBindings", .code = "KEYS", .stream = .helper, .span = .two, .Specimen = @import("specimens/bindings.zig") },
};

/// The state of every specimen, one field per id.
pub const States = states: {
    var names: [entries.len][]const u8 = undefined;
    var types: [entries.len]type = undefined;
    var attributes: [entries.len]std.lang.Type.Struct.FieldAttributes = undefined;
    for (entries, 0..) |entry, i| {
        const State = entry.Specimen.State;
        const default: State = .{};
        names[i] = entry.id;
        types[i] = State;
        attributes[i] = .{ .default_value_ptr = &default };
    }
    const final_names = names;
    const final_types = types;
    const final_attributes = attributes;
    break :states @Struct(.auto, null, &final_names, &final_types, &final_attributes);
};

pub fn count(comptime stream: Stream) usize {
    comptime {
        var total: usize = 0;
        for (entries) |entry| total += @intFromBool(entry.stream == stream);
        return total;
    }
}

/// Find a specimen by its id or its name.
pub fn find(id: []const u8) ?usize {
    inline for (entries, 0..) |entry, i| {
        if (std.mem.eql(u8, entry.id, id) or std.ascii.eqlIgnoreCase(entry.name, id)) return i;
    }
    return null;
}

pub fn draw(comptime entry: Entry, states: *States, shared: *Shared) void {
    entry.Specimen.draw(&@field(states, entry.id), shared);
}

pub fn reset(comptime entry: Entry, states: *States, shared: *Shared) void {
    @field(states, entry.id) = .{};
    if (entry.linked) |group| shared.reset(group);
}

/// Turn on every optional part of a specimen that has a list of them, or several.
pub fn maximize(comptime entry: Entry, states: *States) void {
    const State = entry.Specimen.State;
    const state = &@field(states, entry.id);
    const info = @typeInfo(State).@"struct";
    inline for (info.field_names, info.field_types) |field, Field| {
        if (@typeInfo(Field) != .@"struct" or !@hasField(Field, "show")) continue;
        const show = &@field(state, field).show;
        inline for (comptime @typeInfo(@TypeOf(show.*)).@"struct".field_names) |name| @field(show, name) = true;
    }
}

test "every component and helper has a specimen" {
    try std.testing.expectEqual(21, comptime count(.signal));
    try std.testing.expectEqual(40, comptime count(.readout));
    try std.testing.expectEqual(3, comptime count(.helper));
    try std.testing.expectEqual(0, find("btn").?);
    try std.testing.expectEqual(null, find("nothing"));
}

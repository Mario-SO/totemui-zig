//! 03: a pattern of steps that plays five voices through a filter.
const std = @import("std");
const totemui = @import("totemui");
const frames = @import("console.zig");
const motion = @import("motion.zig");
const synth = @import("synth.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const theme = totemui.theme;
const print = frames.print;
const Deck = frames.Deck;
const State = synth.State;
const Tone = totemui.Tone;

const names = [synth.voices][]const u8{ "KICK", "SNARE", "HAT", "BASS", "LEAD" };
const lanes = [synth.voices][]const u8{ "KCK", "SNR", "HAT", "BAS", "LED" };
const tones = [synth.voices]Tone{ .red, .pink, .blue, .green, .paper };
const shapes = [synth.voices]totemui.readouts.marker.Shape{ .square, .diamond, .tick, .bar, .plus };
const kinds = [synth.voices]totemui.readouts.blip.Kind{ .diamond, .plus, .tick, .dot, .cross };
const keys = [synth.voices]totemui.readouts.face_keys.Key{
    .{ .key = "Z", .action = "KICK", .face = .red },
    .{ .key = "X", .action = "SNARE", .face = .pink },
    .{ .key = "C", .action = "HAT", .face = .blue },
    .{ .key = "V", .action = "BASS", .face = .green },
    .{ .key = "B", .action = "LEAD", .face = .blue },
};
const rows = rows: {
    var list: [synth.voices]totemui.signals.step_grid.Track = undefined;
    for (&list, names, lanes) |*row, name, lane| row.* = .{ .id = name, .name = name, .label = lane };
    break :rows list;
};

const upper = 278;
const lower = 320;
const steps_width = 520;
const voice_width = 240;
const side_width = 148;

pub fn draw(src: std.lang.SourceLocation, state: *State, clock: *totemui.Clock, width: f32) void {
    const console: frames.Console = .init(src, "console-sequencer", "MODULAR SYNTH / SEQUENCER");
    defer console.deinit();
    if (state.playback == .playing) {
        const dt = motion.tick(clock, &console.box.wd);
        if (dt > 0) state.advance(dt);
    }

    console.masthead(.{
        .number = "03",
        .title = "MODULAR SYNTH / SEQUENCER",
        .instrument = "PATTERN A1",
        .keys = &keys,
        .status = print("{d} BPM  /  STEP {d:0>2}  /  {s}", .{
            state.bpm, state.timing().step + 1, if (state.rec) "REC" else "PLAY",
        }),
        .clock = clock,
    });
    {
        const compact = width < 600;
        const deck: Deck = .init(@src(), width >= frames.wide, upper + 1 + lower);
        defer deck.deinit();
        const total = deck.box.wd.contentRect().w;
        const lanes_x = steps_width + 1;
        const side_x = total - side_width;
        const voice_x = side_x - 1 - voice_width;
        const lanes_width = voice_x - 1 - lanes_x;
        const y = upper + 1;
        const steps_title = print("STEPS / {s}", .{if (state.rec) "WRITE" else "EDIT"});
        drawSteps(deck.cell(@src(), steps_title, .{ .w = steps_width, .h = upper }), state, compact);
        drawPads(deck.cell(@src(), "PADS", .{ .y = y, .w = steps_width, .h = lower }), state);
        drawLanes(deck.cell(@src(), "LANES", .{ .x = lanes_x, .w = lanes_width, .h = upper }), state, compact);
        drawFilter(deck.cell(@src(), "FILTER", .{ .x = voice_x, .w = voice_width, .h = upper }), state);
        drawOrbit(deck.cell(@src(), "ORBIT", .{ .x = side_x, .w = side_width, .h = upper }), state, clock);
        drawMix(deck.cell(@src(), "MIX", .{ .x = lanes_x, .y = y, .w = lanes_width, .h = lower }), state);
        drawTransport(deck.cell(@src(), "XPORT", .{ .x = voice_x, .y = y, .w = voice_width, .h = lower }), state);
        drawMode(deck.cell(@src(), "MODE", .{ .x = side_x, .y = y, .w = side_width, .h = lower }), state);
    }
    if (console.pressed(&keys)) |voice| state.hit(voice);
}

fn drawSteps(cell: frames.Cell, state: *State, compact: bool) void {
    defer cell.deinit();
    var pattern: [synth.voices][]bool = undefined;
    for (&pattern, &state.pattern) |*row, *cells| row.* = cells;
    _ = totemui.stepGrid(@src(), .{
        .label = "Step pattern",
        .tracks = &rows,
        .value = &pattern,
        .cell = if (compact) 15 else 30,
        .step = state.timing().step,
        .om = .{ .lamps = true, .playhead = state.playback == .playing },
    }, .{ .tag = "sequencer-steps" });
}

fn drawPads(cell: frames.Cell, state: *State) void {
    defer cell.deinit();
    const row = layout.row(@src(), .{ .gap = 1, .line_gap = 1, .wrap = true }, .{ .expand = .horizontal });
    defer row.deinit();
    for (names, keys, 0..) |name, key, voice| {
        if (frames.pad(@src(), name, key, .{ .id_extra = voice })) state.hit(voice);
    }
}

fn drawLanes(cell: frames.Cell, state: *const State, compact: bool) void {
    defer cell.deinit();
    const now = state.timing();
    const playing = state.playback == .playing;
    var events: [synth.voices][synth.steps]totemui.readouts.event_lanes.Event = undefined;
    var tracks: [synth.voices]totemui.readouts.event_lanes.Track = undefined;
    for (&tracks, &events, state.pattern, 0..) |*track, *list, row, voice| {
        var count: usize = 0;
        for (row, 0..) |on, step| if (on) {
            list[count] = .{
                .time = @floatFromInt(step),
                .shape = shapes[voice],
                .tone = if (playing and step == now.step) .pink else tones[voice],
            };
            count += 1;
        };
        track.* = .{ .id = names[voice], .label = lanes[voice], .events = list[0..count] };
    }
    totemui.eventLanes(@src(), .{
        .tracks = &tracks,
        .length = if (compact) 174 else 240,
        .labels_width = 44,
        .window = .{ .start = -0.5, .end = synth.steps - 0.5 },
        .om = .{ .playhead = .{ .with = .{ .at = now.progress - 0.5, .om = .{ .now = false } } } },
    }, .{});
    totemui.timeAxis(@src(), .{
        .length = if (compact) 180 else 284,
        .elapsed = state.position,
        .span = @ceil(now.duration),
        .ticks = .major,
    }, .{});
}

fn drawFilter(cell: frames.Cell, state: *State) void {
    defer cell.deinit();
    {
        const row = frames.line(@src(), .start);
        defer row.deinit();
        for (
            [_][]const u8{ "CUT", "RES", "DRV", "LFO", "DEC" },
            [_]*f64{ &state.cutoff, &state.resonance, &state.drive, &state.lfo, &state.decay },
            0..,
        ) |name, value, i| _ = totemui.encoder(@src(), .{
            .label = name,
            .value = value,
            // A filter that rings forever would never settle.
            .max = if (i == 1) 95 else 100,
            .om = .{ .label = .on, .value = .on },
        }, .{ .id_extra = i });
    }
    totemui.sparkline(@src(), .{ .samples = &state.waveform(), .plot = .stepped, .om = .{ .latest = .on } }, .{});
}

fn drawOrbit(cell: frames.Cell, state: *const State, clock: *totemui.Clock) void {
    defer cell.deinit();
    const step: f64 = @floatFromInt(state.timing().step);
    var blips: [synth.voices]totemui.readouts.scope.Blip = undefined;
    for (&blips, 0..) |*blip, voice| blip.* = .{
        .id = names[voice],
        .kind = kinds[voice],
        .tone = if (state.envelopes[voice] > 0.5) tones[voice] else .muted,
        .point = state.orbit(voice),
        .tag = if (state.envelopes[voice] > 0.8) names[voice] else null,
    };
    {
        const side = 128;
        const plate: dvui.Options = .{ .min_size_content = .all(side) };
        const field = totemui.parallax(@src(), .{ .clock = clock, .travel = 3, .disabled = state.playback != .playing }, plate);
        defer field.deinit();
        {
            const back = totemui.layer(@src(), .{ .depth = -1 }, .{ .rect = field.bounds() });
            defer back.deinit();
            var painter: totemui.kit.pixels.Painter = .init(back.wd.contentRectScale());
            var x: f32 = 0;
            while (x < side) : (x += 16) painter.rect(x, 0, 1, side, theme.current().line.opacity(0.35));
            painter.finish();
        }
        const front = totemui.layer(@src(), .{ .depth = 1 }, .{ .rect = field.bounds() });
        defer front.deinit();
        totemui.scope(@src(), .{ .blips = &blips, .angle = step / synth.steps * 360, .om = .{ .tags = true } }, .{});
    }
    const outputs = state.mix();
    totemui.value(@src(), .{
        .value = .{ .number = outputs[0] + outputs[1] },
        .treatment = .accent,
        .om = .{ .prefix = .{ .text = "SUM" }, .unit = .{ .text = "VU" } },
    }, .{});
}

fn drawMix(cell: frames.Cell, state: *State) void {
    defer cell.deinit();
    const row = layout.row(@src(), .{ .gap = 2 }, .{});
    defer row.deinit();
    for (state.channels(), 0..) |level, voice| {
        const channel = layout.row(@src(), .{ .gap = 2 }, .{ .id_extra = voice });
        defer channel.deinit();
        _ = totemui.fader(@src(), .{
            .label = lanes[voice],
            .orientation = .vertical,
            .value = &state.levels[voice],
            .om = .{ .label = .on, .value = .on },
        }, .{});
        totemui.meter(@src(), .{
            .value = level,
            .orientation = .vertical,
            .fill = .segmented,
            .om = .{ .scale = .off },
        }, .{ .label = .{ .text = print("{s} level", .{names[voice]}) } });
    }
    const outputs = state.mix();
    for (outputs, [_][]const u8{ "Left output", "Right output" }, 0..) |level, name, i| totemui.meter(@src(), .{
        .value = level,
        .orientation = .vertical,
        .fill = .segmented,
        .om = .{ .peak = @max(outputs[0], outputs[1]), .scale = .off },
    }, .{ .id_extra = i, .label = .{ .text = name } });
}

fn drawTransport(cell: frames.Cell, state: *State) void {
    defer cell.deinit();
    const now = state.timing();
    const transport = totemui.transport(@src(), .{
        .label = "Pattern transport",
        .playback = state.playback,
        .position = state.position,
        .duration = now.duration,
        .om = .{ .status = .on, .clock = .on, .progress = .on },
    }, .{ .tag = "sequencer-transport" });
    if (transport.command) |command| state.command(command);
    _ = totemui.scrubber(@src(), .{
        .label = "Pattern position",
        .value = &state.position,
        .duration = now.duration,
        .step = now.step_length,
        .om = .{ .timecode = .on },
    }, .{});
    const om: totemui.signals.stepper.Om = .{ .label = .on };
    _ = totemui.stepper(@src(), .{
        .label = "BPM",
        .value = &state.bpm,
        .min = 60,
        .max = 200,
        .default_value = 124,
        .om = .{ .label = .on, .delta = .{ .with = .{ .baseline = 124 } } },
    }, .{});
    _ = totemui.stepper(@src(), .{ .label = "SWING", .value = &state.swing, .max = 60, .step = 4, .default_value = 12, .om = om }, .{});
    _ = totemui.stepper(@src(), .{ .label = "OCT", .value = &state.octave, .min = -2, .max = 2, .default_value = 0, .om = om }, .{});
}

fn drawMode(cell: frames.Cell, state: *State) void {
    defer cell.deinit();
    const parts: totemui.signals.toggle.Om = .{ .label = .on, .state = .on };
    _ = totemui.toggle(@src(), .{ .label = "SYNC", .checked = &state.sync, .om = parts }, .{});
    _ = totemui.toggle(@src(), .{ .label = "BYPASS", .checked = &state.bypass, .om = parts }, .{ .tag = "sequencer-bypass" });
    _ = totemui.toggle(@src(), .{ .label = "ARP", .checked = &state.arp, .om = parts }, .{});
    _ = totemui.toggle(@src(), .{ .label = "REC", .checked = &state.rec, .om = parts }, .{ .tag = "sequencer-rec" });
    const patch = layout.column(@src(), .{ .gap = 2 }, .{ .expand = .horizontal, .margin = .{ .y = 4 } });
    defer patch.deinit();
    patched(@src(), "OSC", print("SAW{s}{d}", .{ if (state.octave >= 0) "+" else "", state.octave }), .inverse);
    patched(@src(), "VCF", if (state.bypass) "BYP" else "LP24", if (state.bypass) .plain else .accent);
    patched(@src(), "LFO", print("{d}", .{state.lfo}), .inverse);
    patched(@src(), "ENV", print("D{d}", .{state.decay}), .inverse);
    patched(@src(), "STEP", print("{d:0>2}/16", .{state.timing().step + 1}), .inverse);
    patched(@src(), "ARP", if (state.arp) "ON" else "OFF", if (state.arp) .accent else .plain);
}

fn patched(src: std.lang.SourceLocation, name: []const u8, value: []const u8, treatment: totemui.readouts.value.Treatment) void {
    totemui.chip(src, .{
        .label = name,
        .value = .{ .text = value },
        .treatment = treatment,
        .min_width = 0,
        .gap = 10,
    }, .{ .expand = .horizontal });
}

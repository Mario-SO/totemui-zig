//! The sections of the panel. Each draws one group of controls and readouts from the panel's state.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const directions = @import("../directions.zig").items;
const targets = @import("../specimens/scope.zig").targets;
const motion = @import("../consoles/motion.zig");
const panel = @import("panel.zig");
const Section = @import("place.zig").Section;

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const theme = totemui.theme;
const State = panel.State;

const gap = 4;

pub fn draw(section: Section, state: *State, clock: *totemui.Clock) void {
    switch (section) {
        .levels => drawLevels(state),
        .sequence => drawSequence(state),
        .play => drawPlayback(state),
        .mix => drawMixer(state),
        .knobs => drawKnobs(state),
        .radar => drawRadar(state, clock),
        .position => drawPosition(state, clock),
        .wheel => drawWheel(state),
        .spectrum => drawSpectrum(state),
        .values => drawValues(state),
        .stereo => drawStereo(state),
        .timing => drawTiming(state),
        .pads => drawPads(state),
        .readings => drawReadings(state, clock),
        .output => drawOutput(state),
        .note => drawNote(state),
    }
}

/// What assistive technology calls a section. The two without a name are readouts of others.
pub fn title(section: Section) ?[]const u8 {
    return switch (section) {
        .levels => "Levels",
        .sequence => "Sequence",
        .play => "Playback",
        .mix => "Mixer",
        .knobs => "Parameters",
        .radar => "Scope",
        .position => "Position",
        .wheel => "Idea wheel",
        .spectrum => "Spectrum",
        .values => "Parameter readings",
        .stereo => "Stereo levels",
        .timing, .readings => null,
        .pads => "Triggers",
        .output => "Output",
        .note => "Notes",
    };
}

fn stack(src: std.lang.SourceLocation) *layout.Flex {
    return layout.column(src, .{ .gap = 2 }, .{ .expand = .horizontal });
}

fn line(src: std.lang.SourceLocation) *layout.Flex {
    return layout.row(src, .{ .gap = gap, .cross = .center }, .{});
}

/// A line with its ends at the edges of the section.
fn spread(src: std.lang.SourceLocation) *layout.Flex {
    return layout.row(src, .{ .gap = gap, .cross = .center, .justify = .between }, .{ .expand = .horizontal });
}

/// Meters are blue. Returns the theme to restore.
fn meterTone(tone: totemui.Tone) theme.Theme {
    var tinted = theme.current().*;
    tinted.blue = theme.tone(tone);
    return theme.set(tinted);
}

fn drawLevels(state: *State) void {
    const list = stack(@src());
    defer list.deinit();
    const level = &state.level;
    const result = totemui.fader(@src(), .{ .label = "GAIN", .value = &level.gain, .om = .{
        .label = .{ .with = .{ .tone = .blue, .om = .{ .rule = true } } },
        .value = .{ .with = .{ .om = .{ .unit = .{ .text = "%" } } } },
        .scale = .on,
        .history = .{ .with = .{ .samples = &level.samples, .min = 0, .max = 100, .plot = .filled } },
    } }, .{ .tag = "home-gain" });
    if (result.changed) level.record();
    const peak = state.peak();
    totemui.meter(@src(), .{ .value = level.gain, .om = .{ .peak = peak, .threshold = 85, .scale = .off } }, .{});
    const row = spread(@src());
    defer row.deinit();
    totemui.value(@src(), .{
        .value = .{ .number = peak },
        .treatment = .accent,
        .om = .{ .prefix = .{ .text = "PEAK" } },
    }, .{});
    totemui.delta(@src(), .{ .current = level.gain, .baseline = level.baseline }, .{});
}

fn drawSequence(state: *State) void {
    const list = stack(@src());
    defer list.deinit();
    const playhead = state.timeline.playhead;
    {
        const row = spread(@src());
        defer row.deinit();
        totemui.live(@src(), .{ .state = switch (state.timeline.playback) {
            .playing => .live,
            .paused => .held,
            .stopped => .offline,
        } }, .{});
        totemui.time(@src(), .{ .value = .{ .elapsed = playhead } }, .{});
    }
    var events: [panel.triggers.len][panel.steps]totemui.readouts.event_lanes.Event = undefined;
    var tracks: [panel.triggers.len]totemui.readouts.event_lanes.Track = undefined;
    for (&tracks, &events, panel.triggers, state.tracks) |*track, *buffer, trigger, written| {
        var count: usize = 0;
        var iterator = written.iterator(.{});
        while (iterator.next()) |step| : (count += 1) {
            buffer[count] = .{ .time = @floatFromInt(step), .shape = trigger.shape, .tone = trigger.face.tone() };
        }
        track.* = .{ .id = trigger.key, .label = trigger.label, .events = buffer[0..count] };
    }
    totemui.eventLanes(@src(), .{
        .tracks = &tracks,
        .window = .{ .start = 0, .end = panel.steps },
        .om = .{ .playhead = .{ .with = .{ .at = playhead } } },
    }, .{});
    totemui.timeAxis(@src(), .{ .elapsed = playhead, .span = panel.steps, .ticks = .major }, .{});
}

fn drawPlayback(state: *State) void {
    const list = stack(@src());
    defer list.deinit();
    const timeline = &state.timeline;
    const transport = totemui.transport(@src(), .{
        .label = "Playback",
        .playback = timeline.playback,
        .position = timeline.playhead,
        .duration = panel.steps,
    }, .{ .tag = "home-transport" });
    if (transport.command) |command| state.command(command);
    var position = timeline.playhead;
    const seek = totemui.scrubber(@src(), .{
        .label = "Seek",
        .value = &position,
        .duration = panel.steps,
        .om = .{ .markers = .{ .with = &.{ .{ .time = 4, .shape = .diamond }, .{ .time = 20, .shape = .dot } } } },
    }, .{ .tag = "home-seek" });
    if (seek.changed) state.seek(position);
    _ = totemui.rangeSelector(@src(), .{
        .label = "Loop range",
        .value = &timeline.loop,
        .max = panel.steps,
        .min_span = 1,
        .om = .{ .endpoints = .on },
    }, .{ .tag = "home-loop" });
    const row = spread(@src());
    defer row.deinit();
    _ = totemui.toggle(@src(), .{
        .label = "LOOP",
        .checked = &state.looping,
        .om = .{ .label = .on },
    }, .{ .tag = "home-looping" });
    totemui.counter(@src(), .{
        .current = @floatFromInt(state.events()),
        .total = panel.steps * panel.triggers.len,
    }, .{});
}

const banks = [_]totemui.signals.selector.Option{
    .{ .id = "A", .label = "A" }, .{ .id = "B", .label = "B" }, .{ .id = "C", .label = "C" },
};

fn drawMixer(state: *State) void {
    const list = stack(@src());
    defer list.deinit();
    {
        const row = line(@src());
        defer row.deinit();
        var id: []const u8 = @tagName(state.bank);
        const result = totemui.selector(@src(), .{ .label = "Bank", .options = &banks, .value = &id }, .{ .tag = "home-bank" });
        if (result.changed) state.bank = std.meta.stringToEnum(panel.Bank, id).?;
        totemui.label(@src(), .{ .text = "BANK", .tone = .muted }, .{});
    }
    const row = layout.row(@src(), .{ .gap = gap }, .{});
    defer row.deinit();
    const levels = state.levels();
    for (panel.triggers, state.mix.getPtr(state.bank), levels, 0..) |trigger, *volume, level, i| {
        const channel = layout.column(@src(), .{ .gap = 2, .cross = .center }, .{ .id_extra = i });
        defer channel.deinit();
        const number = i + 1;
        totemui.label(@src(), .{ .text = chrome.print("0{d}", .{number}), .tone = trigger.face.tone() }, .{});
        {
            const pair = layout.row(@src(), .{ .gap = 1, .cross = .center }, .{});
            defer pair.deinit();
            _ = totemui.fader(@src(), .{
                .label = chrome.print("Channel {d}", .{number}),
                .orientation = .vertical,
                .value = volume,
            }, .{ .tag = chrome.print("home-channel-{d}", .{number}) });
            const outer = meterTone(trigger.face.tone());
            defer _ = theme.set(outer);
            totemui.meter(@src(), .{
                .value = level,
                .orientation = .vertical,
                .fill = .segmented,
                .om = .{ .scale = .off },
            }, .{ .label = .{ .text = chrome.print("Output {d}", .{number}) } });
        }
        totemui.value(@src(), .{ .value = .{ .number = volume.* }, .treatment = .plain }, .{});
    }
}

fn drawKnobs(state: *State) void {
    const row = layout.row(@src(), .{ .gap = 5, .cross = .center }, .{});
    defer row.deinit();
    for (std.enums.values(panel.Knob), 0..) |knob, i| _ = totemui.encoder(@src(), .{
        .label = knob.title(),
        .value = state.knobs.getPtr(knob),
        .om = .{ .label = .{ .with = .{ .tone = knob.tone() } }, .value = .on },
    }, .{ .id_extra = i, .tag = chrome.print("home-knob-{t}", .{knob}) });
}

const dial = 128;

fn drawRadar(state: *State, clock: *totemui.Clock) void {
    const point = state.spiral.point();
    {
        const frame = layout.column(@src(), .{}, .{ .rect = .{ .w = dial, .h = dial } });
        defer frame.deinit();
        if (state.scanning) {
            const ms = motion.tick(clock, &frame.wd) * std.time.ms_per_s;
            state.angle = @mod(state.angle + ms * 0.06, 360);
        }
        // The dial has no border of its own here.
        const rs = frame.wd.contentRectScale();
        const outer = dvui.clip(rs.r.insetAll(rs.s));
        defer dvui.clipSet(outer);
        totemui.scope(@src(), .{
            .blips = &(targets[0..4].* ++ [_]totemui.readouts.scope.Blip{
                .{ .id = "xy", .point = point, .kind = .diamond, .tone = .pink },
            }),
            .sweep = if (state.scanning) .scanning else .still,
            .angle = if (state.scanning) state.angle else 45,
        }, .{});
    }
    // Two tags and the switch, spread over the height of the dial.
    const x = dial + 6;
    {
        const place = layout.column(@src(), .{}, .{ .rect = .{ .x = x, .y = 7, .w = 90, .h = 33 } });
        defer place.deinit();
        totemui.dataTag(@src(), .{ .title = "X PAN", .value = .{ .number = point.x } }, .{});
    }
    {
        const place = layout.column(@src(), .{}, .{ .rect = .{ .x = x, .y = 49, .w = 90, .h = 33 } });
        defer place.deinit();
        totemui.dataTag(@src(), .{ .title = "Y TILT", .value = .{ .number = point.y }, .state = .pinned }, .{});
    }
    const place = layout.column(@src(), .{}, .{ .rect = .{ .x = x, .y = 93, .w = 90, .h = 30 } });
    defer place.deinit();
    const row = line(@src());
    defer row.deinit();
    _ = totemui.toggle(@src(), .{ .label = "SCAN", .checked = &state.scanning }, .{ .tag = "home-scan" });
    totemui.stateLamp(@src(), .{ .state = if (state.scanning) .on else .off }, .{});
}

fn drawPosition(state: *State, clock: *totemui.Clock) void {
    const spiral = &state.spiral;
    const frame = layout.column(@src(), .{}, .{ .min_size_content = .all(128) });
    defer frame.deinit();
    if (!spiral.held) spiral.advance(motion.tick(clock, &frame.wd) * std.time.ms_per_s);
    var point = spiral.point();
    const before = dvui.lastFocusedIdInFrame();
    const result = totemui.xyPad(@src(), .{ .label = "Position", .value = &point, .om = .{
        .grid = .{ .with = .{ .om = .{ .quadrants = .{} } } },
        .trail = .{ .with = .{ .points = spiral.points.items() } },
    } }, .{ .tag = "home-position" });
    if (result.changed) spiral.move(point);
    spiral.held = totemui.focusWithin(before);
}

fn drawWheel(state: *State) void {
    const list = layout.column(@src(), .{ .gap = 2, .cross = .center }, .{ .expand = .horizontal });
    defer list.deinit();
    var items = directions;
    for (&items, state.pins) |*item, pin| item.pinned = pin;
    var index: usize = @intFromFloat(state.slot - 1);
    var id = items[index].id;
    const wheel = totemui.wheelSelector(@src(), .{ .label = "Idea direction", .items = &items, .value = &id }, .{ .tag = "home-wheel" });
    if (wheel.changed) {
        for (items, 0..) |item, i| if (std.mem.eql(u8, item.id, id)) {
            index = i;
        };
        state.slot = @floatFromInt(index + 1);
    }
    const row = line(@src());
    defer row.deinit();
    const slot = totemui.stepper(@src(), .{
        .label = "Slot",
        .min = 1,
        .max = items.len,
        .value = &state.slot,
    }, .{ .tag = "home-slot" });
    if (slot.changed) index = @intFromFloat(state.slot - 1);
    _ = totemui.optionRow(@src(), .{ .name = "PIN", .selected = &state.pins[index], .width = 62 }, .{ .tag = "home-pin" });
}

fn drawSpectrum(state: *State) void {
    const list = stack(@src());
    defer list.deinit();
    const spectra = state.spectra();
    var older: [panel.ages - 1][]const f64 = undefined;
    for (&older, spectra[1..]) |*samples, *spectrum| samples.* = spectrum;
    const tuned = state.tuned();
    totemui.spectrum(@src(), .{
        .samples = &spectra[0],
        .height = 29,
        .range = panel.band,
        .cursor = tuned,
        .om = .{ .waterfall = &older },
    }, .{});
    const row = spread(@src());
    defer row.deinit();
    totemui.frequencyTag(@src(), .{ .frequency = "134.95", .state = .idle }, .{});
    totemui.frequencyTag(@src(), .{ .frequency = chrome.print("{d:.2}", .{tuned}), .state = .live }, .{});
}

fn drawValues(state: *State) void {
    const list = stack(@src());
    defer list.deinit();
    {
        const levels = totemui.panel(@src(), .{ .title = "LEVELS" }, .{});
        defer levels.deinit();
        const knobs = std.enums.values(panel.Knob);
        var items: [knobs.len]totemui.readouts.status.Item = undefined;
        for (&items, knobs) |*item, knob| item.* = .{ .label = knob.title(), .value = .{ .number = state.knobs.get(knob) } };
        totemui.status(@src(), .{ .items = &items, .treatment = .accent }, .{});
    }
    const history = state.history();
    totemui.sparkline(@src(), .{ .samples = &history, .plot = .stepped, .om = .{ .latest = .off } }, .{});
}

fn drawStereo(state: *State) void {
    const list = stack(@src());
    defer list.deinit();
    for (
        state.stereo(),
        [_][]const u8{ "L", "R" },
        [_][]const u8{ "Left", "Right" },
        [_]totemui.Tone{ .green, .pink },
        0..,
    ) |level, letter, name, tone, i| {
        const row = layout.row(@src(), .{ .gap = gap, .cross = .center }, .{ .id_extra = i });
        defer row.deinit();
        totemui.label(@src(), .{ .text = letter, .tone = tone }, .{});
        const outer = meterTone(tone);
        defer _ = theme.set(outer);
        totemui.meter(@src(), .{ .value = level, .fill = .segmented, .om = .{ .scale = .off } }, .{ .label = .{ .text = name } });
    }
}

fn drawTiming(state: *State) void {
    const timeline = state.timeline;
    totemui.callout(@src(), .{ .accent = .secondary, .lines = .{
        .first = chrome.print("STEP {d}", .{@floor(timeline.playhead)}),
        .second = chrome.print("IN {d}", .{timeline.loop.start}),
        .third = chrome.print("OUT {d}", .{timeline.loop.end}),
    } }, .{});
}

fn drawPads(state: *State) void {
    const row = layout.row(@src(), .{}, .{});
    defer row.deinit();
    for (panel.triggers, 0..) |trigger, i| {
        const pad = layout.column(@src(), .{ .gap = 2, .cross = .center }, .{ .id_extra = i });
        defer pad.deinit();
        const result = totemui.triggerPad(@src(), .{ .action = trigger.action }, .{
            .tag = chrome.print("home-pad-{s}", .{trigger.key}),
        });
        if (result.hit != null) state.hit(i);
        totemui.binding(@src(), .{ .input = .key, .keys = &.{trigger.key}, .face = trigger.face }, .{});
    }
}

const keys = keys: {
    var list: [panel.triggers.len]totemui.readouts.face_keys.Key = undefined;
    for (&list, panel.triggers) |*key, trigger| key.* = .{ .key = trigger.key, .action = trigger.action, .face = trigger.face };
    const final = list;
    break :keys final;
};

fn drawReadings(state: *const State, clock: *const totemui.Clock) void {
    var close = theme.current().*;
    close.gap = 4;
    const outer = theme.set(close);
    defer _ = theme.set(outer);
    totemui.header(@src(), .{ .title = chrome.print("MIX / {t}", .{state.bank}), .om = .{
        .keys = .{ .with = .{ .keys = &keys } },
        .status = .{ .text = "CH 01 – 04" },
        .readouts = .{ .with = .{ .simulation = .{ .number = 4 }, .motion = .{ .number = clock.fps.rate() } } },
    } }, .{});
}

fn drawOutput(state: *State) void {
    const list = stack(@src());
    defer list.deinit();
    _ = totemui.fader(@src(), .{
        .label = "OUT",
        .value = &state.level.output,
        .om = .{ .label = .on, .value = .on },
    }, .{ .tag = "home-output" });
    totemui.meter(@src(), .{ .value = state.level.output, .fill = .segmented, .om = .{ .scale = .off } }, .{});
}

fn drawNote(state: *State) void {
    const list = stack(@src());
    defer list.deinit();
    const input = totemui.textInput(@src(), .{
        .label = "Note",
        .placeholder = "NOTE",
        .value = .{ .buffer = &state.message },
    }, .{ .tag = "home-note" });
    if (input.submitted) state.addNote();
    const row = spread(@src());
    defer row.deinit();
    totemui.chatOutput(@src(), .{
        .size = .compact,
        .highlight = .ink,
        .width = 175,
        .runs = &.{.{ .text = state.last.text(), .highlight = .green }},
    }, .{});
    const set = totemui.button(@src(), .{ .action = "SET", .disabled = state.note().len == 0 }, .{ .tag = "home-set" });
    if (set.clicked != null) state.addNote();
}

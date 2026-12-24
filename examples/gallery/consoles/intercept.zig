//! 01: a receiver that scans, demodulates and answers to typed commands.
const std = @import("std");
const totemui = @import("totemui");
const chrome = @import("../chrome.zig");
const frames = @import("console.zig");
const motion = @import("motion.zig");
const receiver = @import("receiver.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const print = frames.print;
const Deck = frames.Deck;
const Reception = receiver.Reception;
const State = receiver.State;
const bins = receiver.bins;

const keys = [_]totemui.readouts.face_keys.Key{
    .{ .key = "Q", .action = "CAPT", .face = .red },
    .{ .key = "W", .action = "DEC", .face = .green },
    .{ .key = "E", .action = "INJ", .face = .pink },
    .{ .key = "R", .action = "RPL", .face = .blue },
};
const pads = [_]receiver.Pad{ .capture, .decode, .inject, .replay };
const memories = [_][]const u8{ "433.92", "434.15", "435.05" };

const upper = 343;
const lower = 174;
const bearing_width = 211;
const tune_width = 220;
const chain_width = 160;
const path_width = 148;

pub fn draw(src: std.lang.SourceLocation, state: *State, clock: *totemui.Clock, width: f32) void {
    const console: frames.Console = .init(src, "console-intercept", "RF SPECTRUM / SIGNAL INTERCEPT");
    defer console.deinit();
    const dt = motion.tick(clock, &console.box.wd);
    if (dt > 0) state.advance(dt);

    const heard: Reception = .of(state);
    console.masthead(.{
        .number = "01",
        .title = "RF SPECTRUM / SIGNAL INTERCEPT",
        .instrument = "SDR INTERCEPT",
        .keys = &keys,
        .status = print("RX 01  /  {d:.3} MHZ  /  {t}", .{ heard.tuned, state.mode }),
        .clock = clock,
    });
    {
        const deck: Deck = .init(@src(), width >= frames.wide, upper + 1 + lower);
        defer deck.deinit();
        const total = deck.box.wd.contentRect().w;
        const path_x = total - path_width;
        const chain_x = path_x - 1 - chain_width;
        const tune_x = chain_x - 1 - tune_width;
        const bearing_x = tune_x - 1 - bearing_width;
        const plot: f64 = if (width < 480) 192 else 384;
        drawSpectrum(deck.cell(@src(), "SPECTRUM", .{ .w = bearing_x - 1, .h = upper }), state, &heard, plot);
        drawBearing(deck.cell(@src(), "BEARING", .{ .x = bearing_x, .w = bearing_width, .h = upper }), state, &heard, width);
        drawChain(deck.cell(@src(), "RF CHAIN", .{ .x = chain_x, .w = chain_width, .h = upper }), state, &heard);
        drawTuning(deck.cell(@src(), "TUNE", .{ .x = tune_x, .w = tune_width, .h = upper }), state, &heard);
        drawPath(deck.cell(@src(), "PATH", .{ .x = path_x, .w = path_width, .h = upper }), state, &heard);
        const y = upper + 1;
        drawPads(deck.cell(@src(), "ACTIONS", .{ .x = bearing_x, .y = y, .w = bearing_width, .h = lower }), state, &heard);
        drawLanes(deck.cell(@src(), "BURST", .{ .y = y, .w = bearing_x - 1, .h = lower }), state, plot);
        drawCommand(deck.cell(@src(), "CMD", .{ .x = tune_x, .y = y, .w = total - tune_x, .h = lower }), state);
    }
    if (console.pressed(&keys)) |i| state.hit(pads[i]);
}

fn drawSpectrum(cell: frames.Cell, state: *State, heard: *const Reception, plot: f64) void {
    defer cell.deinit();
    const arena = dvui.currentWindow().arena();
    const waterfall = arena.alloc([]const f64, state.fall.len) catch return;
    for (waterfall, &state.fall) |*row, *levels| row.* = levels;
    const first = heard.at(0);
    const last = heard.at(bins - 1);
    totemui.spectrum(@src(), .{
        .samples = &heard.spectrum,
        .width = plot,
        .height = 84,
        .range = .{ .start = first, .end = last },
        .band = .{ .start = heard.at(state.passband.start), .end = heard.at(state.passband.end) },
        .cursor = if (heard.target()) |target| target.f else null,
        .om = .{
            .peaks = &state.peaks,
            .waterfall = waterfall,
            .axis = .{ .with = .{ .ticks = &.{ first, heard.tuned, last }, .format = hundredths } },
        },
    }, .{});
    _ = totemui.rangeSelector(@src(), .{
        .label = "PASSBAND",
        .length = plot,
        .max = bins,
        .min_span = 1,
        .value = &state.passband,
        .om = .{ .endpoints = .on, .span = .on },
    }, .{ .tag = "intercept-passband" });
    {
        const row = frames.line(@src(), .center);
        defer row.deinit();
        totemui.frequencyTag(@src(), .{ .frequency = print("{d:.3}", .{heard.tuned}), .state = .live }, .{});
        if (heard.target()) |target| {
            totemui.frequencyTag(@src(), .{ .frequency = print("{d:.3}", .{target.f}), .state = .selected }, .{});
        }
        for (memories, 0..) |memory, i| if (drawMemory(@src(), memory, state.lock, i)) {
            _ = state.tune(std.fmt.parseFloat(f64, memory) catch unreachable);
        };
    }
    const peak = std.mem.max(f64, &state.history);
    totemui.sparkline(@src(), .{
        .samples = &state.history,
        .width = plot,
        .height = 32,
        .plot = .stepped,
        .om = .{ .latest = .on, .extrema = .on },
    }, .{});
    totemui.meter(@src(), .{
        .value = heard.rssi,
        .length = plot,
        .fill = .segmented,
        .om = .{ .peak = peak, .threshold = state.squelch, .scale = .off },
    }, .{ .label = .{ .text = "RSSI meter" } });
    const row = frames.line(@src(), .center);
    defer row.deinit();
    totemui.delta(@src(), .{ .baseline = state.baseline, .current = heard.rssi, .om = .{ .current = .on } }, .{});
    totemui.counter(@src(), .{ .current = @floatFromInt(state.decoded % 64), .total = 64 }, .{});
    totemui.live(@src(), .{ .state = if (state.radio == 0) .offline else if (state.capturing) .live else .held }, .{});
    totemui.time(@src(), .{
        .value = .{ .elapsed = if (state.capturing) state.t - state.capture_start else 0 },
        .om = .{ .label = .{ .text = "CAPT" } },
    }, .{});
}

fn hundredths(arena: std.mem.Allocator, value: f64) std.mem.Allocator.Error![]const u8 {
    return arena.print("{d:.2}", .{value});
}

/// A frequency that tunes the receiver when it is clicked.
fn drawMemory(src: std.lang.SourceLocation, memory: []const u8, disabled: bool, index: usize) bool {
    const block = layout.row(src, .{}, .{ .id_extra = index });
    defer block.deinit();
    {
        const alpha = dvui.alpha(if (disabled) 0.5 else 1);
        defer dvui.alphaSet(alpha);
        totemui.frequencyTag(@src(), .{ .frequency = memory, .state = .idle }, .{});
    }
    var control: totemui.kit.control.Control = undefined;
    control.init(@src(), .{ .size = .{}, .disabled = disabled }, .{
        .rect = block.wd.contentRect().justSize(),
        .label = .{ .text = print("Tune {s}", .{memory}) },
    });
    defer control.deinit();
    const clicked = control.click() != null;
    var painter: totemui.kit.pixels.Painter = .init(control.wd.contentRectScale());
    control.drawRing(&painter, .blue);
    painter.finish();
    return clicked;
}

fn drawBearing(cell: frames.Cell, state: *const State, heard: *const Reception, width: f32) void {
    defer cell.deinit();
    var blips: [heard.emitters.len]totemui.readouts.scope.Blip = undefined;
    for (blips[0..heard.count], heard.emitters[0..heard.count], 0..) |*blip, *emitter, i| {
        const a = std.math.degreesToRadians(emitter.bearing);
        const chosen = heard.nearest == i;
        blip.* = .{
            .id = emitter.id.text(),
            .kind = emitter.mode.kind(),
            .tag = if (chosen) emitter.id.text() else null,
            .point = .{ .x = motion.round(@sin(a) * emitter.range), .y = motion.round(@cos(a) * emitter.range) },
            .tone = if (chosen) .pink else if (heard.active[i]) null else .muted,
        };
    }
    {
        var zoom: f32 = if (width < 480) 1 else 1.1;
        const scale = dvui.scale(@src(), .{ .scale = &zoom }, .{});
        defer scale.deinit();
        totemui.scope(@src(), .{
            .blips = blips[0..heard.count],
            .angle = @mod(state.t * 72, 360),
            .om = .{ .tags = true },
        }, .{});
    }
    const drift = heard.drift();
    totemui.dataTag(@src(), .{ .title = "RSSI", .value = .{ .number = heard.rssi }, .state = if (heard.open) .selected else .idle }, .{});
    totemui.dataTag(@src(), .{ .title = "SNR", .value = .{ .text = print("{d} DB", .{heard.snr}) } }, .{});
    totemui.dataTag(@src(), .{
        .title = "DRIFT",
        .value = .{ .text = print("{s}{d} K", .{ if (drift > 0) "+" else "", drift }) },
        .state = if (@abs(drift) > 20) .selected else .idle,
    }, .{});
    totemui.dataTag(@src(), .{
        .title = "BER",
        .value = .{ .text = print("{s}", .{receiver.printRate(heard.errorRate(state.mode)).text()}) },
        .state = if (state.lock) .pinned else .idle,
    }, .{});
    chip(@src(), "TGT", if (heard.target()) |target| target.id.text() else "--", heard.target() != null);
    const khz = motion.round((state.passband.end - state.passband.start) * receiver.bin_mhz * 1000);
    chip(@src(), "BW", print("{d}K", .{khz}), true);
}

fn chip(src: std.lang.SourceLocation, label: []const u8, value: []const u8, lit: bool) void {
    totemui.chip(src, .{
        .label = label,
        .value = .{ .text = value },
        .treatment = if (lit) .inverse else .plain,
        .min_width = 0,
        .gap = 8,
    }, .{});
}

fn drawChain(cell: frames.Cell, state: *State, heard: *const Reception) void {
    defer cell.deinit();
    const row = frames.line(@src(), .start);
    defer row.deinit();
    for ([_][]const u8{ "GAIN", "SQL", "IF", "RF" }, [_]*f64{
        &state.gain, &state.squelch, &state.intermediate, &state.radio,
    }, 0..) |name, value, i| {
        _ = totemui.fader(@src(), .{ .label = name, .orientation = .vertical, .value = value, .om = .{
            .label = .on,
            .value = .on,
            .peak = if (i == 1) .{ .value = heard.rssi } else .off,
        } }, .{ .id_extra = i, .tag = tags[i] });
    }
    totemui.meter(@src(), .{
        .value = heard.rssi,
        .orientation = .vertical,
        .fill = .segmented,
        .om = .{ .peak = std.mem.max(f64, &state.history), .threshold = state.squelch, .scale = .off },
    }, .{ .label = .{ .text = "Signal strength" } });
}

const tags = [_][]const u8{ "intercept-gain", "intercept-squelch", "intercept-if", "intercept-rf" };

fn drawTuning(cell: frames.Cell, state: *State, heard: *const Reception) void {
    defer cell.deinit();
    {
        const row = frames.line(@src(), .start);
        defer row.deinit();
        _ = totemui.encoder(@src(), .{ .label = "COARSE", .value = &state.coarse, .disabled = state.lock, .om = .{
            .label = .on,
            .value = .{ .custom = .init(heard, drawTuned) },
        } }, .{ .tag = "intercept-coarse" });
        _ = totemui.encoder(@src(), .{ .label = "FINE", .value = &state.fine, .disabled = state.lock, .om = .{
            .label = .on,
            .value = .on,
            .delta = .{ .with = .{ .baseline = 50 } },
        } }, .{});
    }
    chrome.choicesInRow(@src(), "MODE", &state.mode);
    const target = heard.target();
    chip(@src(), "TGT", if (target) |found| @tagName(found.mode) else "--", target != null and target.?.mode == state.mode);
}

fn drawTuned(heard: *const Reception, _: totemui.signals.encoder.Reading) void {
    totemui.value(@src(), .{ .value = .{ .text = print("{d:.2}", .{heard.tuned}) } }, .{});
}

fn drawPath(cell: frames.Cell, state: *State, heard: *const Reception) void {
    defer cell.deinit();
    const parts: totemui.signals.toggle.Om = .{ .label = .on, .state = .on };
    _ = totemui.toggle(@src(), .{ .label = "AGC", .checked = &state.agc, .om = parts }, .{});
    _ = totemui.toggle(@src(), .{ .label = "NOTCH", .checked = &state.notch, .om = parts }, .{});
    _ = totemui.toggle(@src(), .{ .label = "SQL", .checked = &state.gate, .om = parts }, .{});
    var lock = state.lock;
    if (totemui.toggle(@src(), .{ .label = "LOCK", .checked = &lock, .om = parts }, .{ .tag = "intercept-lock" }).changed) state.setLock(lock);
    totemui.status(@src(), .{ .treatment = .accent, .items = &.{
        .{ .label = "SQL", .value = .{ .text = if (heard.open) "OPEN" else "SHUT" } },
        .{ .label = "RATE", .value = .{ .text = "2.4M" } },
        .{ .label = "DEPTH", .value = .{ .text = "12B" } },
    } }, .{ .expand = .horizontal });
}

fn drawPads(cell: frames.Cell, state: *State, heard: *const Reception) void {
    defer cell.deinit();
    const names = [_][]const u8{ "CAPTURE", "DECODE", "INJECT", "REPLAY" };
    {
        const grid = layout.column(@src(), .{ .gap = 1 }, .{});
        defer grid.deinit();
        for (0..2) |r| {
            const row = layout.row(@src(), .{ .gap = 1 }, .{ .id_extra = r });
            defer row.deinit();
            for (2 * r..2 * r + 2) |i| {
                const tag = print("intercept-{t}", .{pads[i]});
                if (frames.pad(@src(), names[i], keys[i], .{ .id_extra = i, .tag = tag })) state.hit(pads[i]);
            }
        }
    }
    const row = frames.line(@src(), .center);
    defer row.deinit();
    totemui.stateLamp(@src(), .{ .state = if (heard.open) .on else .off }, .{});
    totemui.stateLamp(@src(), .{ .state = if (state.lock) .selected else if (state.capturing) .pending else .off }, .{});
}

fn drawLanes(cell: frames.Cell, state: *const State, plot: f64) void {
    defer cell.deinit();
    var tracks: [std.enums.values(receiver.Lane).len]totemui.readouts.event_lanes.Track = undefined;
    for (&tracks, std.enums.values(receiver.Lane)) |*track, lane| {
        track.* = .{ .id = @tagName(lane), .label = @tagName(lane), .events = state.lanes.getPtrConst(lane).items() };
    }
    totemui.eventLanes(@src(), .{
        .tracks = &tracks,
        .length = if (plot > 192) plot else 174,
        .labels_width = 44,
        .window = .{ .start = state.t - receiver.span, .end = state.t },
        .om = .{ .playhead = .{ .with = .{ .at = state.t - 0.1, .om = .{ .now = false } } } },
    }, .{});
}

fn drawCommand(cell: frames.Cell, state: *State) void {
    defer cell.deinit();
    {
        const row = frames.line(@src(), .center);
        defer row.deinit();
        const input = totemui.textInput(@src(), .{
            .label = "FREQ / FILTER",
            .placeholder = "433.920  BW 200  PSK",
            .value = .{ .buffer = &state.command },
            .om = .{ .mode = .{ .text = if (state.lock) "LOCKED" else "TUNE" }, .target = .{ .text = "RX 01" } },
        }, .{ .tag = "intercept-command" });
        if (input.submitted) state.run();
        totemui.label(@src(), .{ .text = state.reply.text(), .tone = if (state.failed()) .red else .green }, .{});
    }
    const arena = dvui.currentWindow().arena();
    const entries = arena.alloc(totemui.readouts.log.Entry, state.entries.len) catch return;
    for (entries, state.entries.items()) |*shown, *entry| shown.* = .{
        .id = entry.id,
        .time = .{ .seconds = entry.time },
        .source = @tagName(entry.source),
        .text = entry.text.text(),
        .level = entry.level,
    };
    totemui.log(@src(), .{ .label = "Receiver log", .entries = entries, .lines = 5 }, .{});
}

//! A playable synth with a sequencer. The sound is real: a device opens with the first note.
const std = @import("std");
const totemui = @import("totemui");
const kit = @import("kit.zig");
const engines = @import("engine.zig");
const Speaker = @import("speaker.zig").Speaker;

const dvui = totemui.dvui;
const Note = engines.Note;
const Owner = engines.Owner;
const Scope = engines.Scope;
const Track = totemui.signals.step_grid.Track;

const waves = [_]totemui.signals.selector.Option{
    .{ .id = "sine", .label = "SIN" },
    .{ .id = "triangle", .label = "TRI" },
    .{ .id = "sawtooth", .label = "SAW" },
    .{ .id = "square", .label = "SQR" },
};
/// The rows of the sequence, whose notes are `engine.rows`.
const tracks = [engines.rows.len]Track{
    .{ .id = "72", .label = "C5", .tone = .pink },
    .{ .id = "67", .label = "G4", .tone = .blue },
    .{ .id = "63", .label = "D#4", .tone = .green },
    .{ .id = "60", .label = "C4", .tone = .red },
};
const riff: engines.Pattern = .{
    beat("0010000100100001"),
    beat("0100100001001000"),
    beat("0001001000010010"),
    beat("1000010010000100"),
};
/// The home row plays white keys, as in most music software. The first one is C4.
const typed = [_]dvui.enums.Key{ .a, .w, .s, .e, .d, .f, .t, .g, .y, .h, .u, .j, .k };
const first_typed = 60;
const typed_velocity = 0.8;

fn beat(comptime text: *const [engines.steps]u8) [engines.steps]bool {
    var row: [engines.steps]bool = undefined;
    for (&row, text) |*on, character| on.* = character == '1';
    return row;
}

pub const State = struct {
    score: engines.Score = .{ .pattern = riff },
    /// The step that the sequence is at.
    step: usize = 0,
    /// Notes held on the computer's keyboard.
    held: [typed.len]bool = @splat(false),
    trace: Scope.View = @splat(0),
    clock: totemui.Clock = .init(.fps15),
    /// There is a speaker. It plays what `score` says, and closes when nobody draws the synth.
    awake: bool = false,

    fn command(state: *State, given: totemui.signals.transport.Command) void {
        switch (given) {
            .play => state.score.playing = true,
            .pause, .stop => {
                state.score.playing = false;
                state.step = 0;
            },
            .back => state.step = (state.step + engines.steps - 1) % engines.steps,
            .forward => state.step = (state.step + 1) % engines.steps,
        }
    }

    /// Let go of everything that sounds or moves.
    fn hush(state: *State) void {
        state.score.playing = false;
        state.step = 0;
        state.held = @splat(false);
        state.trace = @splat(0);
        state.awake = false;
    }
};

pub fn draw(state: *State) void {
    const before = dvui.lastFocusedIdInFrame();
    const page = totemui.kit.layout.column(@src(), .{}, .{
        .expand = .horizontal,
        .role = .group,
        .label = .{ .text = "Polyphonic synth" },
    });
    defer page.deinit();
    const owner = page.wd.id;
    if (findSpeaker(state, owner)) |speaker| follow(state, speaker, owner);

    const room = kit.room();
    const inner = @max(200, room - 18);
    drawHeader(state, inner);
    {
        const grid = totemui.kit.layout.column(@src(), .{ .gap = kit.gap }, .{ .expand = .horizontal });
        defer grid.deinit();
        const beside = room >= kit.wide;
        const widths = if (beside) kit.share(2, room, .{ null, null }) else .{ room, room };
        {
            const cells = kit.cells(@src(), beside);
            defer cells.deinit();
            drawTone(&state.score.patch, widths[0]);
            const panel = kit.panel(@src(), "AMP ENVELOPE", widths[1]);
            defer panel.deinit();
            _ = totemui.envelope(@src(), .{
                .label = "Amp",
                .value = &state.score.patch.envelope,
                .width = @min(280, inner),
                .height = 90,
                .om = .{ .values = true },
            }, .{});
        }
        {
            const panel = kit.panel(@src(), "OUTPUT", room);
            defer panel.deinit();
            totemui.waveform(@src(), .{
                .samples = Scope.steady(&state.trace),
                .width = inner,
                .height = 61,
                .bar = 0,
            }, .{});
        }
        drawSequence(state, owner, room, inner);
        drawKeys(state, owner, room, inner);
    }
    typeNotes(state, owner, dvui.lastFocusedIdInFrameSince(before) != null);
}

fn drawHeader(state: *const State, inner: f32) void {
    const bar = kit.bar(@src(), .{ .margin = .{ .h = 8 } });
    defer bar.deinit();
    {
        const row = kit.row(@src(), .{});
        defer row.deinit();
        totemui.value(@src(), .{ .value = .{ .text = "POLY-4" } }, .{});
        totemui.label(@src(), .{ .text = "PLAY A KEY OR START THE SEQUENCE", .tone = .muted }, .{});
    }
    totemui.meter(@src(), .{
        .value = @min(100, 140 * Scope.peak(&state.trace)),
        .fill = .segmented,
        .length = @min(180, inner),
        .om = .{ .scale = .off, .threshold = 90 },
    }, .{ .label = .{ .text = "Output" } });
}

fn drawTone(patch: *engines.Patch, width: f32) void {
    const panel = kit.panel(@src(), "TONE", width);
    defer panel.deinit();
    var wave: []const u8 = @tagName(patch.wave);
    if (totemui.selector(@src(), .{ .label = "Wave", .options = &waves, .value = &wave }, .{}).changed) {
        patch.wave = std.meta.stringToEnum(engines.Wave, wave).?;
    }
    const row = kit.row(@src(), .{});
    defer row.deinit();
    _ = totemui.encoder(@src(), .{
        .label = "CUTOFF",
        .value = &patch.cutoff,
        .min = 80,
        .max = 12_000,
        .curve = .log,
        .default_value = 2400,
        .om = .{ .label = .on, .value = .on },
    }, .{});
    _ = totemui.encoder(@src(), .{
        .label = "RESONANCE",
        .value = &patch.resonance,
        .default_value = 30,
        .om = .{ .label = .on, .value = .on },
    }, .{});
    _ = totemui.encoder(@src(), .{
        .label = "VOLUME",
        .value = &patch.volume,
        .default_value = 60,
        .om = .{ .label = .on, .value = .on },
    }, .{});
}

fn drawSequence(state: *State, owner: dvui.Id, room: f32, inner: f32) void {
    const panel = kit.panel(@src(), "SEQUENCE", room);
    defer panel.deinit();
    const score = &state.score;
    {
        const row = kit.row(@src(), .{});
        defer row.deinit();
        const transport = totemui.transport(@src(), .{
            .label = "Sequence",
            .playback = if (score.playing) .playing else .stopped,
            .position = @floatFromInt(state.step),
            .duration = engines.steps,
        }, .{ .tag = "synth transport" });
        if (transport.command) |command| {
            state.command(command);
            if (command == .play) _ = wake(state, owner);
        }
        _ = totemui.stepper(@src(), .{ .label = "BPM", .value = &score.tempo, .min = 60, .max = 180, .step = 4 }, .{});
        if (totemui.button(@src(), .{ .action = "CLEAR" }, .{}).clicked != null) score.pattern = @splat(@splat(false));
    }
    var rows: [engines.rows.len][]bool = undefined;
    for (&rows, &score.pattern) |*row, *steps| row.* = steps;
    _ = totemui.stepGrid(@src(), .{
        .label = "Sequence",
        .tracks = &tracks,
        .value = &rows,
        .step = if (score.playing) state.step else null,
        .cell = std.math.clamp(@floor((inner - 40) / engines.steps), 12, 26),
    }, .{ .tag = "synth steps" });
}

fn drawKeys(state: *State, owner: dvui.Id, room: f32, inner: f32) void {
    const panel = kit.panel(@src(), "KEYS / A TO K", room);
    defer panel.deinit();
    var active: [typed.len]Note = undefined;
    var count: usize = 0;
    for (state.held, 0..) |down, i| if (down) {
        active[count] = noteOf(i);
        count += 1;
    };
    const large = inner > 420;
    const result = totemui.piano(@src(), .{
        .label = "Keys",
        .from = 48,
        .to = if (large) 84 else 72,
        .cell = @max(12, @floor(inner / @as(f32, if (large) 22 else 15))),
        .height = 96,
        .active = active[0..count],
        .om = .{ .names = .octaves },
    }, .{ .tag = "synth keys" });
    for (result.events) |event| switch (event) {
        .on => |on| press(state, owner, .{ .piano = on.note }, on.note, on.velocity),
        .off => |note| lift(owner, .{ .piano = note }),
    };
}

fn noteOf(index: usize) Note {
    return @intCast(first_typed + index);
}

/// Play on the letters while the keyboard is on something in the synth.
fn typeNotes(state: *State, owner: dvui.Id, inside: bool) void {
    for (dvui.events()) |*event| {
        if (event.handled or event.evt != .key) continue;
        const key = event.evt.key;
        const index = std.mem.findScalar(dvui.enums.Key, &typed, key.code) orelse continue;
        const chord = key.mod.control() or key.mod.command() or key.mod.alt();
        switch (key.action) {
            .down => if (inside and !chord and !state.held[index]) {
                state.held[index] = true;
                press(state, owner, .{ .typed = noteOf(index) }, noteOf(index), typed_velocity);
            },
            .up => release(state, owner, index),
            .repeat => {},
        }
    }
    if (!inside) for (0..typed.len) |index| release(state, owner, index);
}

fn release(state: *State, owner: dvui.Id, index: usize) void {
    if (!state.held[index]) return;
    state.held[index] = false;
    lift(owner, .{ .typed = noteOf(index) });
}

// The speaker lives with the widget: DVUI drops the data of a widget that is no longer drawn, and
// `closeSpeaker` runs.

const speaker_key = "_speaker";

fn findSpeaker(state: *State, owner: dvui.Id) ?*Speaker {
    const speaker = dvui.dataGet(null, owner, speaker_key, *Speaker);
    if (speaker == null and state.awake) state.hush();
    if (speaker != null and !state.awake) {
        // The state was reset, and so is the sound.
        dvui.dataRemove(null, owner, speaker_key);
        return null;
    }
    return speaker;
}

fn wake(state: *State, owner: dvui.Id) ?*Speaker {
    if (dvui.dataGet(null, owner, speaker_key, *Speaker)) |speaker| return speaker;
    const speaker = Speaker.create(dvui.currentWindow().gpa, state.score) catch return null;
    dvui.dataSet(null, owner, speaker_key, speaker);
    dvui.dataSetDeinitFunction(null, owner, speaker_key, closeSpeaker);
    state.awake = true;
    // The next frame begins to follow it.
    dvui.refresh(null, @src(), owner);
    return speaker;
}

fn closeSpeaker(data: *anyopaque) void {
    const speaker: **Speaker = @ptrCast(@alignCast(data));
    speaker.*.destroy();
}

fn press(state: *State, owner: dvui.Id, by: Owner, note: Note, velocity: f64) void {
    const speaker = wake(state, owner) orelse return;
    speaker.lock();
    defer speaker.unlock();
    speaker.engine.press(by, note, velocity);
    dvui.refresh(null, @src(), owner);
}

fn lift(owner: dvui.Id, by: Owner) void {
    const speaker = dvui.dataGet(null, owner, speaker_key, *Speaker) orelse return;
    speaker.lock();
    defer speaker.unlock();
    speaker.engine.lift(by);
}

/// Hand the engine the latest settings, and show what it does.
fn follow(state: *State, speaker: *Speaker, owner: dvui.Id) void {
    speaker.lock();
    speaker.engine.update(state.score);
    speaker.run(dvui.frameTimeNS());
    const active = speaker.engine.active();
    const until = speaker.engine.untilStep();
    const step = speaker.engine.step;
    const view = speaker.engine.scope.read();
    speaker.unlock();

    if (until) |wait| {
        state.step = step;
        // Come back for the next step.
        dvui.timer(owner, @intFromFloat(@max(5, wait * std.time.ms_per_s) * std.time.us_per_ms));
    }
    // The last picture is of silence.
    if (!active or kit.seconds(&state.clock) > 0) state.trace = if (dvui.reduce_motion) @splat(0) else view;
}

test "commands move the sequence" {
    var state: State = .{};
    state.command(.back);
    try std.testing.expectEqual(15, state.step);
    state.command(.forward);
    try std.testing.expectEqual(0, state.step);
    state.command(.play);
    try std.testing.expect(state.score.playing);
    state.step = 5;
    state.command(.stop);
    try std.testing.expect(!state.score.playing);
    try std.testing.expectEqual(0, state.step);
}

test "the letters play a scale from C4" {
    try std.testing.expectEqual(60, noteOf(0));
    try std.testing.expectEqual(.k, typed[noteOf(typed.len - 1) - first_typed]);
    try std.testing.expectEqual(72, noteOf(typed.len - 1));
}

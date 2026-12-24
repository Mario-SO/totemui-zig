//! Recipes: components that work as one, from a channel strip to a message on its way.
const std = @import("std");
const totemui = @import("totemui");
const frames = @import("../section.zig");
const lanes = @import("../specimens/event_lanes.zig");
const Shared = @import("../shared.zig").Shared;

const budget = @import("budget.zig");
const channel_strip = @import("channel_strip.zig");
const instrument = @import("../instrument/sections.zig");
const message = @import("message.zig");
const parameter_monitor = @import("parameter_monitor.zig");
const performance_pad = @import("performance_pad.zig");
const position = @import("position.zig");
const sample_editor = @import("sample_editor.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;

pub const State = struct {
    /// The recipes start from the seeds of the catalog, and then go their own way. Their motion
    /// follows the clock of the gallery, not the one in here.
    own: Shared = .{},
    monitor: bool = true,
    looping: bool = true,
    sparse: bool = false,
    pad: performance_pad.State = .{},
    position: position.State = .{},
    instrument: instrument.State = .{},
    message: message.State = .{},
};

const left = 430;
const right = 254;

pub fn draw(state: *State, shared: *Shared) void {
    const page = layout.column(@src(), .{}, .{ .expand = .horizontal });
    defer page.deinit();
    totemui.label(@src(), .{ .text = "RECIPES", .tone = .green, .om = .{ .rule = true } }, .{
        .margin = .{ .y = 6, .h = 13 },
    });
    const apart = frames.ofWindow(36, 0.06, 72);
    {
        const group = frames.group(@src(), 60, apart - 8);
        defer group.deinit();
        drawLevels(state);
    }
    {
        const group = frames.group(@src(), 60, apart);
        defer group.deinit();
        drawTimeline(state, &shared.clock);
    }
    {
        const group = frames.group(@src(), 60, apart);
        defer group.deinit();
        position.draw(&state.position, &state.own);
    }
    {
        const group = frames.group(@src(), 48, frames.ofWindow(60, 0.1, 112));
        defer group.deinit();
        instrument.draw(&state.instrument, shared);
    }
    const group = frames.group(@src(), 60, apart);
    defer group.deinit();
    message.draw(&state.message, &state.own.instruction, &shared.clock);
}

fn drawLevels(state: *State) void {
    const level = &state.own.level;
    {
        const pair: frames.Pair = .init(@src());
        defer pair.deinit();
        {
            const section = pair.section(@src(), "Channel strip", left);
            defer section.deinit();
            {
                const heading = frames.heading(@src(), "CHANNEL STRIP", .blue);
                defer heading.deinit();
                totemui.live(@src(), .{
                    .state = if (!state.monitor) .offline else if (level.output == 0) .held else .live,
                }, .{ .tag = "recipe-live" });
            }
            channel_strip.draw(@src(), .{
                .level = level,
                .monitor = &state.monitor,
                .room = dvui.parentGet().data().contentRect().w,
                .gain_tag = "recipe-gain",
                .monitor_tag = "recipe-monitor",
            });
            _ = totemui.fader(@src(), .{
                .label = "OUTPUT",
                .value = &level.output,
                .om = .{ .label = .on, .value = .{ .with = .{ .om = .{ .unit = .{ .text = "%" } } } } },
            }, .{ .tag = "recipe-output" });
        }
        const section = pair.section(@src(), "Performance pad", right);
        defer section.deinit();
        frames.heading(@src(), "PERFORMANCE PAD", .blue).deinit();
        performance_pad.draw(@src(), &state.pad);
    }
    const pair: frames.Pair = .init(@src());
    defer pair.deinit();
    {
        const section = pair.section(@src(), "Budget", left);
        defer section.deinit();
        drawBudgets(&state.own.count.used);
    }
    const section = pair.section(@src(), "Parameter monitor", right);
    defer section.deinit();
    frames.heading(@src(), "PARAMETER MONITOR", .green).deinit();
    const row = layout.row(@src(), .{ .gap = 24, .cross = .center }, .{});
    defer row.deinit();
    // The seeds span ten seconds. Nobody knows how long edits take.
    const seeded = std.mem.eql(f64, &level.samples, &(Shared.Level{}).samples);
    parameter_monitor.draw(@src(), .{
        .label = "GAIN",
        .baseline = 60,
        .samples = &level.samples,
        .window = if (seeded) 10 else null,
    });
    const turned = totemui.encoder(@src(), .{ .label = "Gain encoder", .value = &level.gain }, .{ .tag = "recipe-encoder" });
    if (turned.changed) level.record();
}

fn drawBudgets(used: *f64) void {
    {
        const heading = frames.heading(@src(), "BUDGET", .green);
        defer heading.deinit();
        _ = totemui.stepper(@src(), .{
            .label = "Tokens",
            .value = used,
            .max = 1000,
            .step = 100,
            .default_value = 700,
        }, .{ .tag = "recipe-tokens" });
    }
    const row = layout.row(@src(), .{ .gap = 40, .line_gap = 20, .wrap = true }, .{ .expand = .horizontal });
    defer row.deinit();
    budget.draw(@src(), .{ .used = used.*, .total = 1000 });
    budget.draw(@src(), .{ .used = 900, .total = 1000 });
}

fn drawTimeline(state: *State, clock: *totemui.Clock) void {
    const timeline = &state.own.timeline;
    const pair: frames.Pair = .init(@src());
    defer pair.deinit();
    {
        const section = pair.section(@src(), "Sample editor", left);
        defer section.deinit();
        {
            const heading = frames.heading(@src(), "SAMPLE EDITOR", .blue);
            defer heading.deinit();
            frames.setting(@src(), "LOOP", "recipe-loop", &state.looping);
        }
        sample_editor.draw(@src(), .{ .timeline = timeline, .looping = state.looping, .clock = clock });
    }
    const section = pair.section(@src(), "Event lanes", right);
    defer section.deinit();
    {
        const heading = frames.heading(@src(), "EVENT LANES", .green);
        defer heading.deinit();
        frames.setting(@src(), "SPARSE", "recipe-sparse", &state.sparse);
    }
    totemui.eventLanes(@src(), .{
        .tracks = &lanes.tracks,
        .window = .{ .start = 0, .end = sample_editor.duration },
        .density = if (state.sparse) .sparse else .full,
        .om = .{ .playhead = .{ .with = .{ .at = timeline.playhead } } },
    }, .{});
    totemui.timeAxis(@src(), .{
        .elapsed = timeline.playhead,
        .span = sample_editor.duration,
        .ticks = .major,
    }, .{ .margin = .{ .x = 23 } });
}

test {
    _ = sample_editor;
}

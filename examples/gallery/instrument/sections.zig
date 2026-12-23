//! The parts of an instrument, one by one, with the switches that change them. The recipes show
//! these. `board.zig` puts the same parts on one face.
const std = @import("std");
const totemui = @import("totemui");
const channel = @import("channel.zig");
const chrome = @import("../chrome.zig");
const data = @import("data.zig");
const frames = @import("../section.zig");
const scanner = @import("scanner.zig");
const tracking = @import("tracking.zig");
const Shared = @import("../shared.zig").Shared;

const signals = totemui.signals;
const Item = totemui.readouts.idea_wheel.Item;
const Treatment = totemui.readouts.value.Treatment;

pub const State = struct {
    treatment: Treatment = .inverse,
    direction: []const u8 = "expand",
    pins: [data.directions.len]bool = seedPins(),
    scanning: bool = true,
    labels: bool = true,
    panel: bool = false,
};

fn seedPins() [data.directions.len]bool {
    var pins: [data.directions.len]bool = undefined;
    for (&pins, data.directions) |*pin, item| pin.* = item.pinned;
    return pins;
}

const width = 296;

pub fn draw(state: *State, shared: *Shared) void {
    {
        const pair: frames.Pair = .init(@src());
        defer pair.deinit();
        {
            const section = pair.section(@src(), "Header", width);
            defer section.deinit();
            drawHeader(state, shared);
        }
        const section = pair.section(@src(), "Controls", width);
        defer section.deinit();
        drawControls(state, &shared.clock);
    }
    {
        const pair: frames.Pair = .init(@src());
        defer pair.deinit();
        {
            const section = pair.section(@src(), "Idea wheel", width);
            defer section.deinit();
            drawWheel(state);
        }
        const section = pair.section(@src(), "Scope", width);
        defer section.deinit();
        {
            const heading = frames.heading(@src(), "SCOPE", .green);
            defer heading.deinit();
            frames.setting(@src(), "TAGS", "instrument-tags", &state.labels);
            frames.setting(@src(), "SWEEP", "instrument-sweep", &state.scanning);
        }
        tracking.draw(@src(), .{
            .clock = &shared.clock,
            .scanning = state.scanning,
            .labels = state.labels,
        }, .{ .tag = "instrument-tracking" });
    }
    const pair: frames.Pair = .init(@src());
    defer pair.deinit();
    {
        const section = pair.section(@src(), "Scanner", width);
        defer section.deinit();
        {
            const heading = frames.heading(@src(), "SCANNER", .green);
            defer heading.deinit();
            totemui.live(@src(), .{ .state = .live }, .{});
        }
        scanner.draw(@src());
    }
    const section = pair.section(@src(), "Status", width);
    defer section.deinit();
    {
        const heading = frames.heading(@src(), "STATUS", .green);
        defer heading.deinit();
        var id: []const u8 = @tagName(state.treatment);
        const result = totemui.selector(@src(), .{ .label = "Chip treatment", .value = &id, .options = &.{
            .{ .id = "inverse", .label = "INVERSE" },
            .{ .id = "plain", .label = "PLAIN" },
            .{ .id = "accent", .label = "ACCENT" },
        } }, .{ .tag = "instrument-treatment" });
        if (result.changed) state.treatment = std.meta.stringToEnum(Treatment, id).?;
    }
    channel.draw(@src(), .{ .treatment = state.treatment });
}

fn drawHeader(state: *const State, shared: *Shared) void {
    {
        const heading = frames.heading(@src(), "HEADER", .green);
        defer heading.deinit();
        const open = totemui.button(@src(), .{ .action = "BOARD" }, .{
            .label = .{ .text = "Open TOTEMui board" },
            .tag = "instrument-board",
        });
        if (open.clicked != null) shared.open = .instrument;
    }
    var om = data.header;
    om.readouts = .{ .with = .{
        .simulation = .{ .number = 15 },
        .motion = .{ .number = if (state.scanning) shared.clock.fps.rate() else 0 },
    } };
    totemui.header(@src(), .{ .title = "TOTEMUI", .om = om }, .{});
}

fn drawControls(state: *State, clock: *totemui.Clock) void {
    {
        const heading = frames.heading(@src(), "CONTROLS", .green);
        defer heading.deinit();
        const arrange = totemui.button(@src(), .{ .action = if (state.panel) "INLINE" else "PANEL" }, .{
            .label = .{ .text = "Panel layout" },
            .tag = "instrument-panel",
        });
        if (arrange.clicked != null) state.panel = !state.panel;
    }
    totemui.controls(@src(), .{
        .palette = "GLACIER",
        .variants = if (state.panel) "PX 4" else "PX 5",
        .motion = if (state.scanning) chrome.print("{d} FPS", .{clock.fps.rate()}) else "STILL",
        .layout = if (state.panel) .panel else .@"inline",
        .motion_control = if (state.scanning) .init(clock, drawFps) else null,
    }, .{ .tag = "instrument-controls" });
}

fn drawFps(clock: *totemui.Clock, _: totemui.readouts.controls.Reading) void {
    chrome.fps(@src(), "Motion FPS", clock);
}

fn drawWheel(state: *State) void {
    {
        const heading = frames.heading(@src(), "IDEA WHEEL", .green);
        defer heading.deinit();
        const index = Item.find(&data.directions, state.direction) orelse 0;
        var slot: f64 = @floatFromInt(index + 1);
        const stepped = totemui.stepper(@src(), .{ .label = "Slot", .value = &slot, .min = 1, .max = data.directions.len }, .{ .tag = "instrument-slot" });
        const chosen: usize = @intFromFloat(slot - 1);
        if (stepped.changed) state.direction = data.directions[chosen].id;
        const pin = &state.pins[chosen];
        const pinned = totemui.button(@src(), .{ .action = if (pin.*) "UNPIN" else "PIN" }, .{
            .label = .{ .text = "Pin slot" },
            .tag = "instrument-pin",
        });
        if (pinned.clicked != null) pin.* = !pin.*;
    }
    var items = data.directions;
    for (&items, state.pins) |*item, pin| item.pinned = pin;
    _ = totemui.wheelSelector(@src(), .{
        .label = "Idea direction",
        .items = &items,
        .value = &state.direction,
    }, .{ .tag = "instrument-wheel" });
}

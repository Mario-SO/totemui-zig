//! An answer, and the message that asks for a better one. Applying the message streams the answer
//! again.
const std = @import("std");
const totemui = @import("totemui");
const chat = @import("../specimens/chat_output.zig");
const frames = @import("../section.zig");
const trace = @import("trace.zig");
const Shared = @import("../shared.zig").Shared;

const dvui = totemui.dvui;
const signals = totemui.signals;
const Highlight = totemui.readouts.chat_output.Highlight;

const Text = @FieldType(Shared, "instruction");

pub const State = struct {
    highlight: Highlight = .marker,
    /// Large text, over the whole width.
    reading: bool = false,
    /// How much of the answer has arrived.
    revealed: usize = chat.response.len,
    submitted: ?Text = null,
    /// 2026-12-19 13:04:32 UTC, in milliseconds since the Unix epoch.
    sent_at: i64 = 1_797_685_472_000,
    /// When the message was sent on the clock of the frames, which never jumps.
    sent_ns: i128 = 0,
    /// Seconds from sending to applying. Null while the message is on its way.
    applied: ?f64 = 9.1,
    /// Seconds since the message was sent.
    cursor: f64 = 13.3,

    fn pending(state: *const State) bool {
        return state.submitted != null and state.applied == null;
    }

    fn elapsed(state: *const State) f64 {
        return @as(f64, @floatFromInt(dvui.frameTimeNS() - state.sent_ns)) / std.time.ns_per_s;
    }

    fn send(state: *State, instruction: []const u8) void {
        const message = std.mem.trim(u8, instruction, &std.ascii.whitespace);
        if (message.len == 0 or state.pending()) return;
        var text: Text = @splat(0);
        @memcpy(text[0..message.len], message);
        state.submitted = text;
        state.sent_at = @intCast(@divFloor(dvui.realTime(), std.time.ns_per_ms));
        state.sent_ns = dvui.frameTimeNS();
        state.applied = null;
        state.cursor = 0;
        dvui.refresh(null, @src(), null);
    }

    fn acknowledge(state: *State) void {
        const now = state.elapsed();
        state.applied = now;
        state.cursor = now + 1;
        state.revealed = 0;
        dvui.refresh(null, @src(), null);
    }
};

const chat_width = 430;
const trace_width = 254;

/// What the trace needs from its surroundings.
const Scene = struct { state: *State, instruction: *Text };

pub fn draw(state: *State, instruction: *Text, clock: *totemui.Clock) void {
    if (state.revealed < chat.response.len and clock.tick(.readout) > 0) state.revealed += 1;
    if (state.pending() and clock.tick(.motion) > 0) state.cursor = state.elapsed();

    const scene: Scene = .{ .state = state, .instruction = instruction };
    if (state.reading) {
        const section = totemui.kit.layout.column(@src(), .{}, .{
            .expand = .horizontal,
            .role = .group,
            .label = .{ .text = "Chat output" },
        });
        drawChat(state);
        section.deinit();
        const pair: frames.Pair = .init(@src());
        defer pair.deinit();
        const below = pair.section(@src(), "Trace", trace_width);
        defer below.deinit();
        return drawTrace(&scene);
    }
    const pair: frames.Pair = .init(@src());
    defer pair.deinit();
    {
        const section = pair.section(@src(), "Chat output", chat_width);
        defer section.deinit();
        drawChat(state);
    }
    const section = pair.section(@src(), "Trace", trace_width);
    defer section.deinit();
    drawTrace(&scene);
}

fn drawChat(state: *State) void {
    {
        const heading = frames.heading(@src(), "CHAT OUTPUT", .green);
        defer heading.deinit();
        var id: []const u8 = @tagName(state.highlight);
        const result = totemui.selector(@src(), .{ .label = "Highlight", .value = &id, .options = &.{
            .{ .id = "marker", .label = "MARKER" },
            .{ .id = "ink", .label = "INK" },
            .{ .id = "off", .label = "OFF" },
        } }, .{ .tag = "recipe-highlight" });
        if (result.changed) state.highlight = std.meta.stringToEnum(Highlight, id).?;
        const size = totemui.button(@src(), .{ .action = if (state.reading) "SM" else "LG" }, .{
            .label = .{ .text = if (state.reading) "SM Large text" else "LG Large text" },
            .tag = "recipe-large",
        });
        if (size.clicked != null) state.reading = !state.reading;
    }
    totemui.chatOutput(@src(), .{
        .runs = chat.response[0..state.revealed],
        .size = if (state.reading) .reading else .compact,
        .highlight = state.highlight,
        .om = .{
            .header = .{ .text = "TOTEMUI" },
            .time = .{ .value = 12 },
            .streaming = if (state.revealed < chat.response.len) .on else .off,
        },
    }, .{ .expand = .horizontal, .tag = "recipe-chat" });
}

fn drawTrace(scene: *const Scene) void {
    const state = scene.state;
    const instruction = scene.instruction;
    {
        const heading = frames.heading(@src(), "TRACE", .blue);
        defer heading.deinit();
        if (state.pending()) {
            const apply = totemui.button(@src(), .{ .action = "APPLY" }, .{ .tag = "recipe-apply" });
            if (apply.clicked != null) state.acknowledge();
        } else {
            const written = std.mem.sliceTo(instruction, 0);
            const blank = std.mem.trim(u8, written, &std.ascii.whitespace).len == 0;
            const submit = totemui.button(@src(), .{ .action = "SEND", .disabled = blank }, .{ .tag = "recipe-send" });
            if (submit.clicked != null) state.send(written);
        }
    }
    const result = totemui.textInput(@src(), .{
        .label = "Message",
        .value = .{ .buffer = instruction },
        .placeholder = "Enter a message",
        .om = .{ .trace = .init(scene, drawPath) },
    }, .{ .tag = "recipe-message" });
    if (result.submitted) state.send(result.reading.value);
}

fn drawPath(scene: *const Scene, _: signals.text_input.Reading) void {
    const state = scene.state;
    trace.draw(@src(), .{
        .sent_at = state.sent_at,
        .applied = state.applied,
        .cursor = state.cursor,
        .instruction = std.mem.sliceTo(if (state.submitted) |*text| text else scene.instruction, 0),
        .window = .{ .start = -2, .end = @max(15.3, state.cursor + 2) },
        .excerpt = "Play a click…",
    });
}

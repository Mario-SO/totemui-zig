//! Talk to a coding agent, follow what it does and approve the risky step.
const std = @import("std");
const totemui = @import("totemui");
const kit = @import("kit.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const Node = totemui.signals.tree.Node;
const Run = totemui.readouts.chat_output.Run;

const test_files = [_]Node{.{ .id = "retry.test.ts", .label = "RETRY.TEST.TS" }};
const readme: Node = .{ .id = "readme.md", .label = "README.MD" };

const Step = struct { text: []const u8, file: ?[]const u8 = null };
const plan = [_]Step{
    .{ .text = "READ RETRY.TS", .file = "retry.ts" },
    .{ .text = "READ RETRY.TEST.TS", .file = "retry.test.ts" },
    .{ .text = "EDIT RETRY.TS", .file = "retry.ts" },
    .{ .text = "RUN 42 TESTS" },
};
/// How many steps it takes until the file is changed.
const edited_after = 3;

const first_ask = "Why do failed jobs pile up overnight?";
const first_reply = [_]Run{
    .{ .text = "Every job that fails is retried " },
    .{ .text = "at the same moment", .highlight = .red },
    .{ .text = ", so the queue never drains.\n\nI can add " },
    .{ .text = "exponential backoff with jitter", .highlight = .green },
    .{ .text = " in retry.ts. That spreads the load and keeps the order." },
};

const reply_length = 7;

/// Stands in for your model. Swap it for text that streams in.
fn answer(ask: []const u8) [reply_length]Run {
    return .{
        .{ .text = "You asked: " },
        .{ .text = ask, .highlight = .blue },
        .{ .text = "\n\nThis page has no model behind it, so here is a written reply. In your app, stream text into " },
        .{ .text = "chatOutput", .highlight = .pink },
        .{ .text = " and add each tool call to the " },
        .{ .text = "log", .highlight = .pink },
        .{ .text = "." },
    };
}

/// The most bytes in a message.
const ask_size = 256;

const Turn = struct {
    ask: [ask_size]u8 = @splat(0),
    /// Characters of the reply that have come in.
    shown: f64 = 0,
    /// The reply that the session starts with.
    first: bool = false,

    fn question(turn: *const Turn) []const u8 {
        return std.mem.sliceTo(&turn.ask, 0);
    }

    /// The part of the reply that has come in. The runs point into the turn.
    fn reply(turn: *const Turn, buffer: *[reply_length]Run) []const Run {
        const runs = turn.replyWhole(buffer);
        return if (turn.streaming()) cut(runs, @intFromFloat(turn.shown)) else runs;
    }

    fn streaming(turn: *const Turn) bool {
        var buffer: [reply_length]Run = undefined;
        return turn.shown < @as(f64, @floatFromInt(lengthOf(turn.replyWhole(&buffer))));
    }

    fn replyWhole(turn: *const Turn, buffer: *[reply_length]Run) []Run {
        if (turn.first) {
            buffer[0..first_reply.len].* = first_reply;
            return buffer[0..first_reply.len];
        }
        buffer.* = answer(turn.question());
        return buffer;
    }
};

fn lengthOf(runs: []const Run) usize {
    var total: usize = 0;
    for (runs) |run| total += countOf(run.text);
    return total;
}

fn countOf(text: []const u8) usize {
    return std.unicode.utf8CountCodepoints(text) catch text.len;
}

/// Shorten runs in place to a number of characters.
fn cut(runs: []Run, length: usize) []const Run {
    var left = length;
    for (runs, 0..) |*run, i| {
        const count = countOf(run.text);
        if (count <= left) {
            left -= count;
            continue;
        }
        if (left == 0) return runs[0..i];
        var characters: std.unicode.Utf8Iterator = .{ .bytes = run.text, .i = 0 };
        for (0..left) |_| _ = characters.nextCodepointSlice();
        run.text = run.text[0..characters.i];
        return runs[0 .. i + 1];
    }
    return runs;
}

pub const State = struct {
    turns: [max_turns]Turn = turns: {
        var turns: [max_turns]Turn = @splat(.{});
        turns[0] = .{ .first = true, .shown = std.math.inf(f64) };
        @memcpy(turns[0].ask[0..first_ask.len], first_ask);
        break :turns turns;
    },
    turn_count: usize = 1,
    draft: [ask_size]u8 = @splat(0),
    phase: enum { waiting, working, done, denied } = .waiting,
    /// Steps of the plan, with a fraction for the one under way.
    progress: f64 = 0,
    file: ?[]const u8 = "retry.ts",
    view: enum { chat, plan } = .chat,
    mode: []const u8 = "ask",
    model: []const u8 = "large",
    clock: totemui.Clock = .init(.fps15),
    conversation: dvui.ScrollInfo = .{},
    /// Something new was said, so show it.
    reveal: bool = true,
    journal: kit.Journal = journal: {
        @setEvalBranchQuota(20_000);
        var journal: kit.Journal = .{};
        journal.write(.{ .source = "TOOL" }, "SEARCH \"RETRY\"", .{});
        journal.write(.{ .source = "TOOL", .level = .good }, "3 FILES FOUND", .{});
        break :journal journal;
    },

    /// The oldest turn makes room for a new one.
    const max_turns = 24;
    const characters_per_second = 90;
    const steps_per_second = 0.8;

    fn last(state: *State) *Turn {
        return &state.turns[state.turn_count - 1];
    }

    fn streaming(state: *State) bool {
        return state.last().streaming();
    }

    fn step(state: *const State) usize {
        return @min(plan.len, @as(usize, @intFromFloat(state.progress)));
    }

    /// Percent of the context that is used.
    fn context(state: *const State) usize {
        return @min(100, 38 + state.turn_count * 6 + state.step() * 4);
    }

    fn moving(state: *State) bool {
        return state.phase == .working or state.streaming();
    }

    fn advance(state: *State, seconds: f64) void {
        if (seconds == 0) return;
        if (state.streaming()) {
            state.last().shown += seconds * characters_per_second;
            state.reveal = true;
        }
        if (state.phase != .working) return;
        const before = state.step();
        state.progress += seconds * steps_per_second;
        for (plan[before..state.step()], before..) |done, i| {
            const level: totemui.LogLevel = if (i == plan.len - 1) .good else .info;
            state.journal.write(.{ .source = "TOOL", .level = level }, "{s}", .{done.text});
            if (done.file) |file| state.file = file;
        }
        if (state.step() == plan.len) state.phase = .done;
    }

    fn canSend(state: *State) bool {
        const ask = std.mem.trim(u8, std.mem.sliceTo(&state.draft, 0), " ");
        return ask.len > 0 and !state.streaming();
    }

    /// `at_once` shows the whole reply, for people who asked for less motion.
    fn send(state: *State, at_once: bool) void {
        if (!state.canSend()) return;
        if (state.turn_count == max_turns) {
            @memmove(state.turns[0 .. max_turns - 1], state.turns[1..]);
            state.turn_count -= 1;
        }
        const ask = std.mem.trim(u8, std.mem.sliceTo(&state.draft, 0), " ");
        var turn: Turn = .{ .shown = if (at_once) std.math.inf(f64) else 0 };
        @memcpy(turn.ask[0..ask.len], ask);
        state.turns[state.turn_count] = turn;
        state.turn_count += 1;
        state.draft = @splat(0);
        state.reveal = true;
    }

    fn approve(state: *State, at_once: bool) void {
        state.phase = .working;
        if (at_once) state.advance(@as(f64, plan.len) / steps_per_second);
    }

    fn deny(state: *State) void {
        state.phase = .denied;
        state.journal.write(.{ .source = "TOOL", .level = .warn }, "EDIT DENIED", .{});
    }
};

pub fn draw(state: *State) void {
    if (state.moving()) state.advance(kit.seconds(&state.clock));

    const page = layout.column(@src(), .{}, .{
        .expand = .horizontal,
        .role = .group,
        .label = .{ .text = "Agent workspace" },
    });
    defer page.deinit();
    drawHeader(state);

    const room = kit.room();
    const beside = room >= kit.wide;
    const widths = if (beside) kit.share(3, room, .{ 210, null, 230 }) else .{ room, room, room };
    const cells = kit.cells(@src(), beside);
    defer cells.deinit();
    drawFiles(state, widths[0]);
    drawSession(state, widths[1]);
    const side = layout.column(@src(), .{ .gap = 8 }, .{});
    defer side.deinit();
    drawBudget(state, widths[2]);
    const panel = kit.panel(@src(), "ACTIVITY", widths[2]);
    defer panel.deinit();
    totemui.log(@src(), .{
        .label = "Activity",
        .entries = state.journal.entries(dvui.currentWindow().arena()),
        .lines = 9,
        .width = kit.full,
        .om = .{ .source = false },
    }, .{ .expand = .horizontal });
}

fn drawHeader(state: *State) void {
    const bar = kit.bar(@src(), .{ .margin = .{ .h = 8 } });
    defer bar.deinit();
    {
        const row = kit.row(@src(), .{});
        defer row.deinit();
        const word, const tone: totemui.Tone = if (state.phase == .working)
            .{ "WORKING", .green }
        else if (state.streaming())
            .{ "REPLYING", if (state.phase == .waiting) .pink else .green }
        else if (state.phase == .waiting)
            .{ "NEEDS YOU", .pink }
        else
            .{ "READY", .green };
        totemui.value(@src(), .{ .value = .{ .text = "JOB-RUNNER" } }, .{});
        totemui.stateLamp(@src(), .{ .state = if (state.moving()) .pending else .on, .om = .{ .word = false } }, .{});
        totemui.label(@src(), .{ .text = word, .tone = tone }, .{});
    }
    {
        const row = kit.row(@src(), .{});
        defer row.deinit();
        _ = totemui.dropdown(@src(), .{ .label = "Model", .value = &state.model, .options = &.{
            .{ .id = "large", .label = "LARGE" },
            .{ .id = "fast", .label = "FAST" },
        } }, .{});
        _ = totemui.selector(@src(), .{ .label = "Mode", .value = &state.mode, .options = &.{
            .{ .id = "plan", .label = "PLAN" },
            .{ .id = "ask", .label = "ASK" },
            .{ .id = "auto", .label = "AUTO" },
        } }, .{});
    }
}

fn drawFiles(state: *State, width: f32) void {
    const panel = kit.panel(@src(), "FILES", width);
    defer panel.deinit();
    const edited = state.step() >= edited_after;
    const sources = [_]Node{
        .{ .id = "queue.ts", .label = "QUEUE.TS" },
        .{
            .id = "retry.ts",
            .label = "RETRY.TS",
            .tone = if (edited) .green else .paper,
            .note = if (edited) "+9 −2" else null,
        },
        .{ .id = "worker.ts", .label = "WORKER.TS" },
    };
    _ = totemui.tree(@src(), .{
        .label = "Files",
        .nodes = &.{
            .{ .id = "src", .label = "SRC", .children = &sources },
            .{ .id = "test", .label = "TEST", .children = &test_files },
            readme,
        },
        .selected = &state.file,
        .expanded = .{ .initially = &.{ "src", "test" } },
        .width = null,
    }, .{});
}

fn drawSession(state: *State, width: f32) void {
    const panel = kit.panel(@src(), "SESSION", width);
    defer panel.deinit();
    {
        var view: []const u8 = @tagName(state.view);
        const tabs = totemui.tabs(@src(), .{ .label = "Session", .value = &view, .tabs = &.{
            .{ .id = "chat", .label = "CHAT" },
            .{ .id = "plan", .label = "PLAN", .count = @floatFromInt(plan.len - state.step()) },
        } }, .{ .expand = .horizontal, .tag = "agent session" });
        defer tabs.deinit();
        if (tabs.changed) {
            state.view = std.meta.stringToEnum(@TypeOf(state.view), view).?;
            state.reveal = true;
        }
        switch (state.view) {
            .chat => drawConversation(state),
            .plan => drawPlan(state),
        }
    }
    drawAlert(state);
    drawMessage(state);
}

fn drawConversation(state: *State) void {
    const reader = kit.reader(@src(), &state.conversation, .{
        .label = .{ .text = "Conversation" },
        .min_size_content = .height(290),
        .max_size_content = .height(290),
        .tag = "agent conversation",
    });
    defer reader.deinit();
    defer if (state.reveal) {
        // The height of what was just drawn is known on the next frame.
        state.conversation.scrollToOffset(.vertical, dvui.max_float_safe);
        state.reveal = false;
    };
    const turns = layout.column(@src(), .{ .gap = 14 }, .{ .expand = .horizontal });
    defer turns.deinit();
    for (state.turns[0..state.turn_count], 0..) |*turn, i| {
        const stack = layout.column(@src(), .{ .gap = 8 }, .{ .id_extra = i, .expand = .horizontal });
        defer stack.deinit();
        {
            const line = layout.row(@src(), .{ .gap = 8 }, .{ .expand = .horizontal });
            defer line.deinit();
            totemui.label(@src(), .{ .text = "YOU", .tone = .pink }, .{});
            totemui.kit.text.paragraph(@src(), turn.question(), .{ .color = totemui.theme.tone(.muted) }, .{});
        }
        var buffer: [reply_length]Run = undefined;
        totemui.chatOutput(@src(), .{
            .runs = turn.reply(&buffer),
            .size = .compact,
            .highlight = .ink,
            .width = kit.full,
            .om = .{ .streaming = if (turn.streaming()) .on else .off },
        }, .{ .expand = .horizontal });
    }
}

fn drawPlan(state: *const State) void {
    const stack = layout.column(@src(), .{ .gap = 8 }, .{});
    defer stack.deinit();
    for (plan, 0..) |step, i| {
        var done = i < state.step();
        _ = totemui.optionRow(@src(), .{
            .name = step.text,
            .selected = &done,
            .disabled = true,
            .width = 180,
        }, .{ .id_extra = i });
    }
}

fn drawAlert(state: *State) void {
    switch (state.phase) {
        .waiting => _ = totemui.alert(@src(), .{
            .title = "EDIT RETRY.TS AND RUN THE TESTS?",
            .level = .warn,
            .content = .{ .text = "4 steps, 1 file changed." },
            .action = .init(state, drawAnswers),
            .width = kit.full,
        }, .{ .expand = .horizontal }),
        .done => {
            const alert = totemui.alert(@src(), .{
                .title = "42 TESTS PASSED",
                .level = .good,
                .content = .{ .text = "retry.ts now backs off with jitter." },
                .dismissible = true,
                .width = kit.full,
            }, .{ .expand = .horizontal, .tag = "agent done" });
            if (alert.dismissed != null) state.phase = .denied;
        },
        .working, .denied => {},
    }
}

fn drawAnswers(state: *State, _: totemui.readouts.alert.Reading) void {
    const row = layout.row(@src(), .{}, .{});
    defer row.deinit();
    const allow = totemui.button(@src(), .{ .action = "ALLOW" }, .{ .tag = "agent allow" });
    const deny = totemui.button(@src(), .{ .action = "DENY" }, .{ .tag = "agent deny" });
    if (allow.clicked != null) state.approve(dvui.reduce_motion);
    if (deny.clicked != null) state.deny();
}

fn drawMessage(state: *State) void {
    const row = kit.row(@src(), .{});
    defer row.deinit();
    const input = totemui.textInput(@src(), .{
        .label = "Message",
        .placeholder = "ASK FOR A CHANGE",
        .value = .{ .buffer = &state.draft },
    }, .{ .tag = "agent message" });
    const button = totemui.button(@src(), .{ .action = "SEND", .disabled = !state.canSend() }, .{});
    if (input.submitted or button.clicked != null) state.send(dvui.reduce_motion);
}

fn drawBudget(state: *const State, width: f32) void {
    const panel = kit.panel(@src(), "BUDGET", width);
    defer panel.deinit();
    const context = state.context();
    totemui.label(@src(), .{ .text = kit.print("CONTEXT {d}%", .{context}), .tone = .muted }, .{});
    totemui.meter(@src(), .{
        .value = @floatFromInt(context),
        .fill = .segmented,
        .length = 190,
        .om = .{ .scale = .off, .threshold = 90 },
    }, .{ .label = .{ .text = "Context used" } });
    totemui.status(@src(), .{ .treatment = .accent, .items = &.{
        .{ .label = "TURNS", .value = .{ .number = @floatFromInt(state.turn_count) } },
        .{ .label = "TOOL CALLS", .value = .{ .number = @floatFromInt(state.journal.count) } },
        .{ .label = "FILES", .value = .{ .number = if (state.step() >= edited_after) 1 else 0 } },
    } }, .{});
}

const testing = std.testing;

fn say(state: *State, text: []const u8) void {
    state.draft = @splat(0);
    @memcpy(state.draft[0..text.len], text);
}

test "runs are cut between characters" {
    var runs = [_]Run{ .{ .text = "ab" }, .{ .text = "c×d", .highlight = .red }, .{ .text = "e" } };
    try testing.expectEqual(6, lengthOf(&runs));
    try testing.expectEqual(6, lengthOf(cut(&runs, 9)));
    const some = cut(&runs, 4);
    try testing.expectEqual(2, some.len);
    try testing.expectEqualStrings("c×", some[1].text);
    try testing.expectEqual(1, cut(&runs, 2).len);
    try testing.expectEqual(0, cut(&runs, 0).len);
}

test "a reply streams in after a question, one at a time" {
    var state: State = .{};
    try testing.expect(!state.streaming());
    state.send(false);
    try testing.expectEqual(1, state.turn_count);
    say(&state, "  Add a test ");
    state.send(false);
    try testing.expectEqual(2, state.turn_count);
    try testing.expectEqualStrings("Add a test", state.last().question());
    try testing.expectEqual(0, state.draft[0]);
    try testing.expect(state.streaming());
    state.advance(0.1);
    var buffer: [reply_length]Run = undefined;
    try testing.expectEqualStrings("You asked", state.last().reply(&buffer)[0].text);
    say(&state, "And another");
    state.send(false);
    try testing.expectEqual(2, state.turn_count);
    state.advance(10);
    try testing.expect(!state.streaming());
    try testing.expectEqual(reply_length, state.last().reply(&buffer).len);
}

test "old turns make room" {
    var state: State = .{};
    for (0..State.max_turns + 2) |i| {
        say(&state, if (i % 2 == 0) "even" else "odd");
        state.send(true);
    }
    try testing.expectEqual(State.max_turns, state.turn_count);
    try testing.expect(!state.turns[0].first);
    try testing.expectEqualStrings("odd", state.last().question());
}

test "an approved plan runs step by step" {
    var state: State = .{};
    state.approve(false);
    state.advance(1);
    try testing.expectEqual(0, state.step());
    state.advance(1.5);
    try testing.expectEqual(2, state.step());
    try testing.expectEqualStrings("retry.test.ts", state.file.?);
    try testing.expectEqualStrings("READ RETRY.TEST.TS", state.journal.latest());
    state.advance(3);
    try testing.expectEqual(.done, state.phase);
    try testing.expectEqualStrings("RUN 42 TESTS", state.journal.latest());
    try testing.expectEqual(6, state.journal.count);
    try testing.expectEqual(60, state.context());
}

test "without motion the plan is done at once, and a denied one never runs" {
    var state: State = .{};
    state.approve(true);
    try testing.expectEqual(.done, state.phase);
    try testing.expectEqual(plan.len, state.step());
    state = .{};
    state.deny();
    try testing.expect(!state.moving());
    try testing.expectEqualStrings("EDIT DENIED", state.journal.latest());
}

//! The templates: each of them works, fits a phone and shows its source.
const std = @import("std");
const totemui = @import("totemui");
const gallery = @import("gallery");
const support = @import("support.zig");

const dvui = totemui.dvui;
const testing = dvui.testing;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const Template = gallery.Template;
/// What `Mod` stands for in a shortcut.
const chord: dvui.enums.Mod = if (@import("builtin").target.os.tag.isDarwin()) .lcommand else .lcontrol;

const Scene = struct {
    var app: gallery.App = .{};

    fn frame() !dvui.App.Result {
        gallery.frame(&app);
        return .ok;
    }
};
const frame = Scene.frame;
const templates = &Scene.app.views.templates;

/// A window that shows all of a template.
fn open(template: Template) !testing {
    const stage = try support.openAt(.{ .w = 1300, .h = 1400 });
    gallery.init();
    Scene.app = .{ .view = .templates };
    templates.open(template, .preview);
    try steps(4);
    return stage;
}

/// Each step takes a tenth of a second.
fn steps(count: usize) !void {
    for (0..count) |_| _ = try support.step(frame);
}

fn clickAt(tag: []const u8, x: f32, y: f32) !void {
    try support.moveTo(tag, x, y);
    try testing.click(.left);
    try steps(2);
}

fn click(tag: []const u8) !void {
    try support.click(tag, frame);
    try steps(2);
}

fn clipboard() []const u8 {
    return dvui.currentWindow().backend.impl.clipboard orelse "";
}

fn write(text: []const u8) !void {
    try testing.writeText(text);
    try steps(1);
}

/// Whether a journal has an entry with this text.
fn says(journal: anytype, text: []const u8) !bool {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    for (journal.entries(arena.allocator())) |entry| if (std.mem.eql(u8, entry.text, text)) return true;
    return false;
}

test "every template draws, with its source" {
    var stage = try open(.monitor);
    defer stage.deinit();
    for (std.enums.values(Template)) |template| {
        templates.open(template, .preview);
        try steps(4);
        try expect(dvui.tagGet("template source") == null);
        templates.open(template, .source);
        try steps(4);
        try testing.expectVisible("template source");
    }
}

test "the tabs open a template from the start, and the switch shows its files" {
    var stage = try open(.monitor);
    defer stage.deinit();
    templates.screen.monitor.live = false;
    try clickAt("templates", 230, 12);
    try expectEqual(.launch, std.meta.activeTag(templates.screen));
    try clickAt("templates", 30, 12);
    try expect(templates.screen.monitor.live);

    const views = try support.sizeOf("template view");
    try clickAt("template view", views.w - 20, views.h / 2);
    try expectEqual(.source, templates.view);
    try click("template copy");
    try expect(std.mem.find(u8, clipboard(), "pub fn draw(state: *State) void") != null);
    try expect(std.mem.startsWith(u8, clipboard(), "//! Watch services"));

    // The keyboard scrolls the source, and another file begins at its top.
    try support.focus("template source", frame);
    try support.tap(.page_down, frame);
    try expect(templates.source.scroll.viewport.y > 0);
    try clickAt("template files", 140, 12);
    try expectEqual(1, templates.source.file);
    try expectEqual(0, templates.source.scroll.viewport.y);
    try click("template copy");
    try expect(std.mem.find(u8, clipboard(), "pub const Journal") != null);
}

test "templates fit narrow windows" {
    const Narrow = struct {
        var width: f32 = 0;
        var needed: f32 = 0;

        fn draw() !dvui.App.Result {
            const page = totemui.kit.layout.column(@src(), .{}, .{ .rect = .{ .w = width, .h = 3000 } });
            defer page.deinit();
            gallery.views.draw(.templates, &Scene.app.views, &Scene.app.shared);
            needed = if (dvui.minSizeGet(page.wd.id)) |size| size.w else 0;
            return .ok;
        }
    };
    var stage = try support.openAt(.{ .w = 1300, .h = 3000 });
    defer stage.deinit();
    gallery.init();
    Scene.app = .{ .view = .templates };
    for ([_]f32{ 1224, 366, 296 }) |width| {
        Narrow.width = width;
        for (std.enums.values(Template)) |template| {
            for ([_]@TypeOf(templates.view){ .preview, .source }) |view| {
                templates.open(template, view);
                for (0..6) |_| _ = try support.step(Narrow.draw);
                errdefer std.debug.print("{t} needs {d} of {d}\n", .{ template, Narrow.needed, width });
                try expect(Narrow.needed > 0);
                try expect(Narrow.needed <= width);
            }
        }
    }
}

// Monitor.

test "commands select a service, and a restart asks first" {
    var stage = try open(.monitor);
    defer stage.deinit();
    const state = &templates.screen.monitor;
    try testing.pressKey(.k, chord);
    try steps(3);
    try expect(state.palette);
    // The palette has the keyboard at once.
    try write("cache");
    try support.tap(.enter, frame);
    try steps(2);
    try expect(!state.palette);
    try expectEqual(.cache, state.selected);

    try click("monitor restart");
    try expect(state.asking);
    try click("monitor confirm");
    try expect(!state.asking);
    try expectEqualStrings("RESTARTING", state.journal.latest());
    try steps(65);
    try expect(try says(&state.journal, "BACK UP"));
}

test "the charts share a cursor, a rule is saved and P pauses" {
    var stage = try open(.monitor);
    defer stage.deinit();
    const state = &templates.screen.monitor;
    try support.focus("monitor load", frame);
    try support.tap(.home, frame);
    try expectEqual(0, state.cursor);

    try testing.pressKey(.k, chord);
    try steps(3);
    try write("rules");
    try support.tap(.enter, frame);
    try steps(3);
    try expectEqual(.rules, state.view);
    try click("monitor save");
    try expectEqualStrings("LOAD ABOVE 85% FOR 5 MIN ON", state.journal.latest());

    try support.tap(.p, frame);
    try expect(!state.live);
    const time = state.time;
    try steps(15);
    try expectEqual(time, state.time);
    try support.tap(.p, frame);
    try expect(state.live);
}

test "the map and the table share a country" {
    var stage = try open(.monitor);
    defer stage.deinit();
    const state = &templates.screen.monitor;
    state.live = false;
    state.view = .map;
    try steps(4);
    try expectEqualStrings("BRA", state.region);
    // The last row, and then the dial, by way of the plot.
    const table = try support.sizeOf("monitor edges");
    try clickAt("monitor edges", 10, table.h - 8);
    try expectEqualStrings("JPN", state.region);
    const map = try support.sizeOf("monitor map");
    try clickAt("monitor map", map.w / 2, map.h - 40);
    try support.tap(.tab, frame);
    try support.tap(.home, frame);
    try expectEqualStrings("USA", state.region);
}

test "a service over the limit raises an alert that can be dismissed" {
    var stage = try open(.monitor);
    defer stage.deinit();
    const state = &templates.screen.monitor;
    state.live = false;
    state.rule.limit = 1;
    try steps(3);
    try testing.expectVisible("monitor alarm");
    try click("monitor alarm dismiss");
    try expectEqual(.gateway, state.quiet);
}

// Synth. The backend of the tests has no audio, so the engine runs with the frames.

fn loud() bool {
    for (templates.screen.synth.trace) |sample| if (@abs(sample) > 0.02) return true;
    return false;
}

fn quiet() bool {
    for (templates.screen.synth.trace) |sample| if (@abs(sample) > 0.005) return false;
    return true;
}

test "letters play notes" {
    var stage = try open(.synth);
    defer stage.deinit();
    const state = &templates.screen.synth;
    // The letters belong to the synth only while the keyboard is in it.
    try support.tap(.a, frame);
    try expect(!state.awake);

    try support.focus("synth keys", frame);
    try support.hold(.a, .none);
    try steps(4);
    try expect(state.held[0]);
    try expect(loud());
    try support.letGo(.a);
    try steps(20);
    try expect(!state.held[0]);
    try expect(quiet());
}

test "the sequence plays until it stops" {
    var stage = try open(.synth);
    defer stage.deinit();
    const state = &templates.screen.synth;
    try clickAt("synth transport", 72, 12);
    try expect(state.score.playing);
    try steps(6);
    try expect(loud());
    try expect(state.step > 0);
    try clickAt("synth transport", 103, 12);
    try expect(!state.score.playing);
    try steps(25);
    try expect(quiet());
    try expectEqual(0, state.step);
}

test "the sound ends with the view, and with a reset" {
    var stage = try open(.synth);
    defer stage.deinit();
    const state = &templates.screen.synth;
    try clickAt("synth transport", 72, 12);
    try expect(state.awake);
    Scene.app.view = .catalog;
    try steps(3);
    Scene.app.view = .templates;
    try steps(3);
    try expect(!state.awake);
    try expect(!state.score.playing);

    try clickAt("synth transport", 72, 12);
    try steps(4);
    try expect(loud());
    // A reset goes back to the first template, so set the synth back by itself.
    state.* = .{};
    try steps(3);
    try expect(quiet());
    try expect(!state.awake);
}

// Agent.

test "the agent edits when it is allowed, and answers" {
    dvui.reduce_motion = true;
    defer dvui.reduce_motion = false;
    var stage = try open(.agent);
    defer stage.deinit();
    const state = &templates.screen.agent;
    try click("agent allow");
    try expectEqual(.done, state.phase);
    try testing.expectVisible("agent done");
    try expect(try says(&state.journal, "RUN 42 TESTS"));

    try support.focus("agent message", frame);
    try write("Add a test");
    try support.tap(.enter, frame);
    try steps(3);
    try expectEqual(2, state.turn_count);
    try expectEqual(std.math.inf(f64), state.turns[1].shown);
    try expectEqualStrings("Add a test", std.mem.sliceTo(&state.turns[1].ask, 0));
    try expectEqual(0, state.draft[0]);
    // The conversation follows what was said last.
    const conversation = state.conversation;
    try expect(conversation.virtual_size.h <= conversation.viewport.h or conversation.viewport.y > 0);
}

test "a reply streams in, and a refusal is noted" {
    var stage = try open(.agent);
    defer stage.deinit();
    const state = &templates.screen.agent;
    try click("agent deny");
    try expectEqual(.denied, state.phase);
    try expectEqualStrings("EDIT DENIED", state.journal.latest());
    try support.focus("agent message", frame);
    try write("Why?");
    try support.tap(.enter, frame);
    try steps(2);
    const begun = state.turns[1].shown;
    try steps(5);
    const later = state.turns[1].shown;
    try expect(later > begun);
    try steps(40);
    const whole = state.turns[1].shown;
    try steps(5);
    try expect(whole > later);
    try expectEqual(whole, state.turns[1].shown);
}

// Launch.

test "the count runs, holds for a station and ends with an abort" {
    var stage = try open(.launch);
    defer stage.deinit();
    const state = &templates.screen.launch;
    // It cannot start before every station is ready.
    try click("launch count");
    try expect(!state.running);
    try click("launch all go");
    try click("launch count");
    try expect(state.running);
    try steps(15);
    try expect(try says(&state.journal, "INTERNAL POWER"));

    try click("WEATHER");
    try expect(!state.running);
    try expectEqualStrings("HOLD", state.journal.latest());
    try testing.expectVisible("launch all go");

    try click("launch abort");
    try expect(state.asking);
    try click("launch confirm");
    try expect(state.aborted);
    try click("launch recycle");
    try expect(!state.aborted);
    try expectEqual(-20, state.time);
    try expectEqualStrings("COUNT RECYCLED", state.journal.latest());
}

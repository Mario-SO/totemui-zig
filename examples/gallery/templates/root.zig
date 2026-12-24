//! Complete screens to start from, each with its source.
const std = @import("std");
const totemui = @import("totemui");
const code = @import("code.zig");
const kit = @import("kit.zig");
const Shared = @import("../shared.zig").Shared;

const agent = @import("agent.zig");
const launch = @import("launch.zig");
const monitor = @import("monitor.zig");
const synth = @import("synth.zig");

const layout = totemui.kit.layout;

/// The most that the page takes.
pub const width = 1224;

pub const Template = enum {
    monitor,
    synth,
    agent,
    launch,

    fn about(template: Template) []const u8 {
        return switch (template) {
            .monitor => "Watch services, compare their history and act on one that misbehaves. Try ⌘K or Ctrl K.",
            .synth => "A playable synth with real sound. Use the mouse, the A to K keys or the sequencer.",
            .agent => "Talk to a coding agent, follow each step and approve the risky one. The replies are scripted.",
            .launch => "Poll the stations, run the count and follow the flight.",
        };
    }

    fn files(template: Template) []const code.File {
        const shared: code.File = .{ .name = "kit.zig", .source = @embedFile("kit.zig") };
        return switch (template) {
            .monitor => &.{ .{ .name = "monitor.zig", .source = @embedFile("monitor.zig") }, shared },
            .synth => &.{
                .{ .name = "synth.zig", .source = @embedFile("synth.zig") },
                .{ .name = "engine.zig", .source = @embedFile("engine.zig") },
                .{ .name = "speaker.zig", .source = @embedFile("speaker.zig") },
                shared,
            },
            .agent => &.{ .{ .name = "agent.zig", .source = @embedFile("agent.zig") }, shared },
            .launch => &.{ .{ .name = "launch.zig", .source = @embedFile("launch.zig") }, shared },
        };
    }
};

/// The template on the screen. The others start over when they come back.
const Screen = union(Template) {
    monitor: monitor.State,
    synth: synth.State,
    agent: agent.State,
    launch: launch.State,

    fn open(template: Template) Screen {
        return switch (template) {
            inline else => |tag| @unionInit(Screen, @tagName(tag), .{}),
        };
    }

    fn draw(screen: *Screen) void {
        switch (screen.*) {
            .monitor => |*state| monitor.draw(state),
            .synth => |*state| synth.draw(state),
            .agent => |*state| agent.draw(state),
            .launch => |*state| launch.draw(state),
        }
    }
};

pub const View = enum { preview, source };

pub const State = struct {
    view: View = .preview,
    screen: Screen = .open(.monitor),
    source: code.State = .{},

    /// Show a template from the start.
    pub fn open(state: *State, template: Template, view: View) void {
        state.* = .{ .view = view, .screen = .open(template) };
    }
};

const pages = [_]totemui.signals.tabs.Tab{
    .{ .id = "monitor", .label = "MONITOR" },
    .{ .id = "synth", .label = "SYNTH" },
    .{ .id = "agent", .label = "AGENT" },
    .{ .id = "launch", .label = "LAUNCH" },
};

pub fn draw(state: *State, _: *Shared) void {
    const page = layout.column(@src(), .{}, .{ .expand = .horizontal });
    defer page.deinit();
    totemui.label(@src(), .{ .text = "TEMPLATES", .tone = .green, .om = .{ .rule = true } }, .{ .margin = .{ .h = 8 } });
    drawProse("Complete screens to start from. Each one is a single file that imports only totemui, plus one small shared file.", 0);

    var id: []const u8 = @tagName(state.screen);
    const tabs = totemui.tabs(@src(), .{ .label = "Templates", .tabs = &pages, .value = &id }, .{
        .expand = .horizontal,
        .margin = .{ .y = 16 },
        .tag = "templates",
    });
    defer tabs.deinit();
    if (tabs.changed) state.open(std.meta.stringToEnum(Template, id).?, state.view);
    const template = std.meta.activeTag(state.screen);
    drawAbout(state, template);
    // Each template gets widgets of its own, with nothing left of the one before.
    const body = layout.column(@src(), .{}, .{
        .id_extra = @backingInt(template),
        .expand = .horizontal,
    });
    defer body.deinit();
    switch (state.view) {
        .preview => state.screen.draw(),
        .source => code.draw(&state.source, template.files()),
    }
}

fn drawAbout(state: *State, template: Template) void {
    const bar = kit.bar(@src(), .{ .margin = .{ .y = 4, .h = 14 } });
    defer bar.deinit();
    drawProse(template.about(), 1);
    var view: []const u8 = @tagName(state.view);
    const selector = totemui.selector(@src(), .{ .label = "View", .value = &view, .options = &.{
        .{ .id = "preview", .label = "PREVIEW" },
        .{ .id = "source", .label = "SOURCE" },
    } }, .{ .tag = "template view" });
    if (selector.changed) state.open(template, std.meta.stringToEnum(View, view).?);
}

/// Muted text in lines of a comfortable length.
fn drawProse(string: []const u8, id: usize) void {
    const line = @min(546, kit.room());
    totemui.kit.text.paragraph(@src(), string, .{ .color = totemui.theme.tone(.muted), .line = 16 }, .{
        .id_extra = id,
        .expand = .none,
        .min_size_content = .width(line),
        .max_size_content = .width(line),
    });
}

test {
    _ = code;
    _ = kit;
    _ = agent;
    _ = launch;
    _ = monitor;
    _ = synth;
    _ = @import("engine.zig");
}

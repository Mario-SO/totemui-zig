//! One point as a pad, a trail, a grid and two panels. Beside it, callouts in every accent.
const std = @import("std");
const totemui = @import("totemui");
const frames = @import("../section.zig");
const Shared = @import("../shared.zig").Shared;

const layout = totemui.kit.layout;
const signals = totemui.signals;

pub const State = struct {
    system: totemui.readouts.grid.System = .cartesian,
    display: totemui.readouts.grid.Display = .both,
    /// Show a grid on the pad.
    plot: bool = false,
    /// Show the trail on the pad.
    overlay: bool = false,
    solid: bool = false,
    content: bool = true,
    third: bool = true,
};

const pad_width = 362;
const plot_width = 284;
const Option = signals.selector.Option;
const systems = [_]Option{ .{ .id = "cartesian", .label = "XY" }, .{ .id = "polar", .label = "POLAR" } };
const displays = [_]Option{
    .{ .id = "grid", .label = "PLOT" },
    .{ .id = "coordinates", .label = "PAIR" },
    .{ .id = "both", .label = "BOTH" },
};

/// What the previews need to know about their surroundings.
const Scene = struct { state: *State, own: *Shared };

pub fn draw(state: *State, own: *Shared) void {
    const scene: Scene = .{ .state = state, .own = own };
    {
        const pair: frames.Pair = .init(@src());
        defer pair.deinit();
        {
            const section = pair.section(@src(), "XY pad", pad_width);
            defer section.deinit();
            drawPad(&scene);
        }
        const section = pair.section(@src(), "Grid", plot_width);
        defer section.deinit();
        drawGrid(&scene);
    }
    const pair: frames.Pair = .init(@src());
    defer pair.deinit();
    {
        const section = pair.section(@src(), "Panel", pad_width);
        defer section.deinit();
        drawPanels(state, own.point());
    }
    const section = pair.section(@src(), "Callout", plot_width);
    defer section.deinit();
    drawCallouts(state);
}

/// Things side by side, with the spare room between them.
fn spread(src: std.lang.SourceLocation) *layout.Flex {
    return layout.row(src, .{ .gap = 12, .line_gap = 12, .justify = .between, .wrap = true }, .{ .expand = .horizontal });
}

fn drawPad(scene: *const Scene) void {
    const state = scene.state;
    {
        const heading = frames.heading(@src(), "XY PAD", .blue);
        defer heading.deinit();
        frames.setting(@src(), "GRID", "recipe-pad-grid", &state.plot);
        frames.setting(@src(), "SOLID", "recipe-pad-solid", &state.solid);
    }
    const row = spread(@src());
    defer row.deinit();
    var point = scene.own.point();
    const result = totemui.xyPad(@src(), .{
        .label = "Position",
        .value = &point,
        .x_label = "X PAN",
        .y_label = "Y TILT",
        .om = .{
            .axis_labels = .{ .custom = .plain(drawAxisLabels) },
            .grid = if (state.plot) .on else .off,
            .coordinates = .on,
            .trail = if (state.overlay) .{ .with = .{ .points = &scene.own.points, .path = pathOf(state) } } else .off,
        },
    }, .{ .tag = "recipe-xy" });
    if (result.changed) scene.own.move(point);
    _ = totemui.optionRow(@src(), .{
        .name = "MOVEMENT TRAIL",
        .selected = &state.overlay,
        .width = 150,
        .om = .{ .preview = .{ .custom = .init(scene, drawTrail) } },
    }, .{ .tag = "recipe-trail" });
}

/// The standard captions, with more room around them.
fn drawAxisLabels(reading: signals.xy_pad.Reading) void {
    const row = layout.row(@src(), .{ .gap = 16 }, .{ .margin = .{ .y = 8, .h = 9 } });
    defer row.deinit();
    totemui.label(@src(), .{ .text = reading.x_label, .tone = .blue }, .{});
    totemui.label(@src(), .{ .text = reading.y_label, .tone = .pink }, .{});
}

fn pathOf(state: *const State) totemui.readouts.movement_trail.Path {
    return if (state.solid) .solid else .fading;
}

fn drawTrail(scene: *const Scene, _: signals.option_row.Reading) void {
    totemui.movementTrail(@src(), .{ .points = &scene.own.points, .path = pathOf(scene.state) }, .{});
}

fn drawGrid(scene: *const Scene) void {
    const state = scene.state;
    // The options and their preview sit a pixel further apart here.
    var loose = totemui.theme.current().*;
    loose.gap = 9;
    const outer = totemui.theme.set(loose);
    defer _ = totemui.theme.set(outer);
    {
        const heading = frames.heading(@src(), "GRID", .green);
        defer heading.deinit();
        var id: []const u8 = @tagName(state.system);
        const result = totemui.selector(@src(), .{ .label = "System", .value = &id, .options = &systems }, .{ .tag = "recipe-system" });
        if (result.changed) state.system = std.meta.stringToEnum(@TypeOf(state.system), id).?;
    }
    var id: []const u8 = @tagName(state.display);
    const result = totemui.selector(@src(), .{
        .label = "Display",
        .value = &id,
        .options = &displays,
        .om = .{ .preview = .{ .custom = .init(scene, drawPlot) } },
    }, .{ .tag = "recipe-display" });
    if (result.changed) state.display = std.meta.stringToEnum(@TypeOf(state.display), id).?;
}

fn drawPlot(scene: *const Scene, _: signals.selector.Reading) void {
    totemui.grid(@src(), .{
        .point = scene.own.point(),
        .system = scene.state.system,
        .display = scene.state.display,
        .x_range = .{ .min = -64, .max = 64 },
        .y_range = .{ .min = -64, .max = 64 },
        .om = .{ .point = true },
    }, .{ .tag = "recipe-plot" });
}

fn drawPanels(state: *State, point: totemui.Point) void {
    {
        const heading = frames.heading(@src(), "PANEL", .green);
        defer heading.deinit();
        frames.setting(@src(), "CONTENT", "recipe-content", &state.content);
    }
    const row = spread(@src());
    defer row.deinit();
    const Style = totemui.readouts.panel.TitleStyle;
    for (
        [_][]const u8{ "PAN", "TILT" },
        [_]Style{ .tab, .caption },
        [_]f64{ point.x, point.y },
        0..,
    ) |title, style, number, i| {
        const panel = totemui.panel(@src(), .{
            .title = title,
            .title_style = style,
            .om = .{ .content = if (state.content) .on else .off },
        }, .{ .id_extra = i });
        defer panel.deinit();
        if (panel.filled) totemui.value(@src(), .{ .value = .{ .number = number }, .treatment = .plain }, .{});
    }
}

fn drawCallouts(state: *State) void {
    {
        const heading = frames.heading(@src(), "CALLOUT", .green);
        defer heading.deinit();
        frames.setting(@src(), "THIRD", "recipe-third", &state.third);
    }
    const row = spread(@src());
    defer row.deinit();
    for (std.enums.values(totemui.readouts.callout.Accent), 0..) |accent, i| totemui.callout(@src(), .{
        .accent = accent,
        .lines = .{ .first = "SIG 35", .second = "SNR -7", .third = "DUR 6.9s" },
        .om = .{ .third = if (state.third) .on else .off },
    }, .{ .id_extra = i });
}

//! Layers that shift by whole pixels under the pointer.
//!
//!     const field = totemui.parallax(@src(), .{ .clock = &clock }, .{ .expand = .horizontal });
//!     defer field.deinit();
//!     {
//!         const back = totemui.layer(@src(), .{ .depth = -1 }, .{ .rect = field.bounds() });
//!         defer back.deinit();
//!         drawGrid();
//!     }
//!     drawContent(); // Stays put.
//!
//! Outside a field a layer is a plain container, so a component can use layers without knowing
//! where it will be placed.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("types.zig");
const pad_range = @import("internal/position.zig").pad_range;
const round = @import("internal/range.zig").round;
const Clock = @import("clock.zig").Clock;

const AxisRange = types.AxisRange;
const Point = types.Point;

/// What moves the layers. Units run from -1 to 1 on each axis.
pub const Input = union(enum) {
    /// The pointer's position over the field.
    pointer,
    /// Device orientation in degrees. DVUI has no motion sensors, so the host supplies them.
    tilt: struct { gamma: ?f64, beta: ?f64 },
    manual: Point,
    /// A point on a pad, such as the value of an XYPad. Up on the pad moves layers up.
    pad: struct { point: Point, x_range: AxisRange = pad_range, y_range: AxisRange = pad_range },
};

pub const FieldProps = struct {
    /// Layers move on the clock's motion channel.
    clock: *Clock,
    /// Pixels that a layer at depth 1 moves at the edge of the field.
    travel: f64 = 4,
    disabled: bool = false,
    input: Input = .pointer,
};

/// The stationary parent. Offsets come from this widget, which never moves, so a layer cannot
/// feed its own movement back into the pointer's position.
pub fn parallax(src: std.lang.SourceLocation, props: FieldProps, opts: dvui.Options) *Field {
    const field = dvui.widgetAlloc(Field);
    field.init(src, props, opts);
    return field;
}

pub const Field = struct {
    wd: dvui.WidgetData,
    unit: Point,
    travel: f64,
    outer: ?*Field,
    layout: dvui.BasicLayout = .{},

    const State = struct { unit: Point = .{ .x = 0, .y = 0 }, held: bool = false, touch: bool = false };

    /// The field being drawn. Layers read it, as React components read a context.
    var active: ?*Field = null;

    fn init(self: *Field, src: std.lang.SourceLocation, props: FieldProps, opts: dvui.Options) void {
        const defaults: dvui.Options = .{ .name = "Parallax" };
        self.* = .{
            .wd = .init(src, .{}, defaults.override(opts)),
            .unit = .{ .x = 0, .y = 0 },
            .travel = if (std.math.isFinite(props.travel)) props.travel else 4,
            .outer = active,
        };
        self.wd.register();
        self.wd.borderAndBackground(.{ .fade = 0 });
        self.unit = self.follow(props);
        dvui.parentSet(self.widget());
        active = self;
    }

    pub fn deinit(self: *Field) void {
        defer if (dvui.widgetIsAllocated(self)) dvui.widgetFree(self);
        active = self.outer;
        self.wd.minSizeSetAndRefresh();
        self.wd.minSizeReportToParent();
        dvui.parentReset(self.wd.id, self.wd.parent);
    }

    /// The whole content area, for a layer that fills the field.
    pub fn bounds(self: *Field) dvui.Rect {
        return self.wd.contentRect().justSize();
    }

    fn follow(self: *Field, props: FieldProps) Point {
        const state = dvui.dataGetPtrDefault(null, self.wd.id, "_parallax", State, .{});
        if (props.disabled or dvui.reduce_motion) {
            state.* = .{};
            return state.unit;
        }
        const target: Point = switch (props.input) {
            .manual => |point| return .{ .x = clampUnit(point.x), .y = clampUnit(point.y) },
            .pad => |pad| return .{
                .x = padUnit(pad.point.x, pad.x_range),
                .y = -padUnit(pad.point.y, pad.y_range),
            },
            .tilt => |tilt| .{ .x = tiltUnit(tilt.gamma), .y = tiltUnit(tilt.beta) },
            .pointer => target: {
                const mouse = self.watch(state) orelse {
                    state.unit = .{ .x = 0, .y = 0 };
                    return state.unit;
                };
                const area = self.wd.borderRectScale().r;
                break :target .{
                    .x = pointerUnit(mouse.x, area.x, area.w),
                    .y = pointerUnit(mouse.y, area.y, area.h),
                };
            },
        };
        const beat = props.clock.tick(.motion) > 0;
        // Hold still during a press, or a control would slide out from under the pointer.
        if (beat and !state.held) state.unit = target;
        return state.unit;
    }

    /// Where the pointer is, if it is over the field or was pressed there. Nothing is handled:
    /// the events still belong to the widgets inside.
    fn watch(self: *Field, state: *State) ?dvui.Point.Physical {
        const area = self.wd.borderRectScale().r;
        for (dvui.events()) |*event| {
            if (event.evt != .mouse) continue;
            const mouse = event.evt.mouse;
            if (mouse.button != .none) state.touch = mouse.button.touch();
            switch (mouse.action) {
                .press => if (mouse.button == .left and area.contains(mouse.p)) {
                    state.held = true;
                },
                .release => if (mouse.button == .left) {
                    state.held = false;
                },
                else => {},
            }
        }
        // A finger has no position until it touches, so there is nothing to follow.
        if (state.touch) return null;
        const mouse = dvui.currentWindow().mouse_pt;
        const over = area.contains(mouse) and dvui.clipGet().contains(mouse);
        return if (over or state.held) mouse else null;
    }

    pub fn widget(self: *Field) dvui.Widget {
        return .init(self, data, rectFor, screenRectScale, minSizeForChild);
    }

    pub fn data(self: *Field) *dvui.WidgetData {
        return self.wd.validate();
    }

    pub fn rectFor(self: *Field, id: dvui.Id, min: dvui.Size, e: dvui.Options.Expand, g: dvui.Options.Gravity) dvui.Rect {
        return self.layout.rectFor(self.bounds(), id, min, e, g);
    }

    pub fn screenRectScale(self: *Field, rect: dvui.Rect) dvui.RectScale {
        return self.wd.contentRectScale().rectToRectScale(rect);
    }

    pub fn minSizeForChild(self: *Field, size: dvui.Size) void {
        self.wd.minSizeMax(self.wd.options.padSize(self.layout.minSizeForChild(size)));
    }
};

pub const LayerProps = struct {
    /// From -1, which moves against the pointer, to 1, which moves with it.
    depth: f64 = 0,
    /// Decorative layers ignore the pointer. Set this for a layer with controls on it.
    interactive: bool = false,
};

/// Everything drawn before `deinit` moves together.
pub fn layer(src: std.lang.SourceLocation, props: LayerProps, opts: dvui.Options) *Layer {
    const result = dvui.widgetAlloc(Layer);
    result.init(src, props, opts);
    return result;
}

pub const Layer = struct {
    wd: dvui.WidgetData,
    offset: dvui.Point,
    ignored: bool,
    layout: dvui.BasicLayout = .{},

    /// Decorative layers being drawn. Controls inside them do not react to the pointer.
    var ignoring: usize = 0;

    /// Whether the widget being drawn sits on a decorative layer.
    pub fn decorative() bool {
        return ignoring > 0;
    }

    fn init(self: *Layer, src: std.lang.SourceLocation, props: LayerProps, opts: dvui.Options) void {
        const defaults: dvui.Options = .{ .name = "Layer" };
        const field = Field.active;
        self.* = .{
            .wd = .init(src, .{}, defaults.override(opts)),
            .offset = if (field) |f| .{
                .x = @floatCast(layerOffset(f.unit.x, f.travel, props.depth)),
                .y = @floatCast(layerOffset(f.unit.y, f.travel, props.depth)),
            } else .{},
            .ignored = field != null and !props.interactive,
        };
        self.wd.register();
        if (self.ignored) ignoring += 1;
        dvui.parentSet(self.widget());
    }

    pub fn deinit(self: *Layer) void {
        defer if (dvui.widgetIsAllocated(self)) dvui.widgetFree(self);
        if (self.ignored) ignoring -= 1;
        self.wd.minSizeSetAndRefresh();
        self.wd.minSizeReportToParent();
        dvui.parentReset(self.wd.id, self.wd.parent);
    }

    pub fn widget(self: *Layer) dvui.Widget {
        return .init(self, data, rectFor, screenRectScale, minSizeForChild);
    }

    pub fn data(self: *Layer) *dvui.WidgetData {
        return self.wd.validate();
    }

    pub fn rectFor(self: *Layer, id: dvui.Id, min: dvui.Size, e: dvui.Options.Expand, g: dvui.Options.Gravity) dvui.Rect {
        return self.layout.rectFor(self.wd.contentRect().justSize(), id, min, e, g);
    }

    /// Children keep their place in the layout and move on the screen only.
    pub fn screenRectScale(self: *Layer, rect: dvui.Rect) dvui.RectScale {
        return self.wd.contentRectScale().rectToRectScale(rect.offsetPoint(self.offset));
    }

    pub fn minSizeForChild(self: *Layer, size: dvui.Size) void {
        self.wd.minSizeMax(self.wd.options.padSize(self.layout.minSizeForChild(size)));
    }
};

fn clampUnit(value: f64) f64 {
    return if (std.math.isFinite(value)) std.math.clamp(value, -1, 1) else 0;
}

fn pointerUnit(position: f64, start: f64, length: f64) f64 {
    if (!(length > 0)) return 0;
    return clampUnit(2 * (position - start) / length - 1);
}

fn padUnit(value: f64, range: AxisRange) f64 {
    return pointerUnit(value, range.min, range.max - range.min);
}

fn tiltUnit(degrees: ?f64) f64 {
    return clampUnit((degrees orelse return 0) / 45);
}

fn layerOffset(unit: f64, travel: f64, depth: f64) f64 {
    return round(unit * travel * clampUnit(depth));
}

test "a pointer reads as a unit from the middle of the field" {
    try std.testing.expectEqual(-1, pointerUnit(10, 10, 200));
    try std.testing.expectEqual(0, pointerUnit(110, 10, 200));
    try std.testing.expectEqual(1, pointerUnit(900, 10, 200));
    try std.testing.expectEqual(0, pointerUnit(5, 0, 0));
}

test "a pad and a tilt read as units too" {
    try std.testing.expectEqual(0.5, padUnit(32, pad_range));
    try std.testing.expectEqual(-1, tiltUnit(-90));
    try std.testing.expectEqual(0, tiltUnit(null));
}

test "layers move by whole pixels, scaled by their depth" {
    try std.testing.expectEqual(4, layerOffset(1, 4, 1));
    try std.testing.expectEqual(-2, layerOffset(0.5, 4, -1));
    try std.testing.expectEqual(4, layerOffset(1, 4, 7));
    try std.testing.expectEqual(0, layerOffset(1, 4, std.math.nan(f64)));
}

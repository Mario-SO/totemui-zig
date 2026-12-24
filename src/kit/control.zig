//! The focusable part of a control: one widget that turns DVUI's events into meaningful ones.
//!
//! `dvui.clicked` covers a plain button. The components also need drags in logical pixels,
//! double clicks, settled scrolling, a cancelled drag, the loss of focus, and a focus ring that
//! shows for the keyboard only. All of that lives here, once.
//!
//!     var control: Control = undefined;
//!     control.init(@src(), .{ .size = size, .disabled = disabled }, frame.inside(opts, label));
//!     defer control.deinit();
//!     while (control.next()) |input| switch (input) {
//!         .press, .drag => |pointer| ...,
//!         .key => |key| if (mine(key)) control.consume(),
//!         else => {},
//!     };
//!     // Paint last, so that the picture shows this frame's events.
//!     var painter: Painter = .init(control.wd.contentRectScale());
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const wheel = @import("../internal/wheel.zig");
const theme = @import("../theme.zig");
const Layer = @import("../parallax.zig").Layer;
const Painter = @import("pixels.zig").Painter;

/// A pointer position in logical pixels from the control's top left corner.
pub const Pointer = struct {
    x: f32,
    y: f32,
    /// Shift is held.
    fine: bool,
};

pub const Input = union(enum) {
    press: Pointer,
    drag: Pointer,
    release: Pointer,
    /// The drag ended without a release, because something else took the pointer.
    cancel,
    /// Follows the release of a second click.
    double_click,
    /// A key went down or repeated. Call `consume` if the control uses it.
    key: dvui.Event.Key,
    key_up: dvui.Event.Key,
    blur,
    /// Whole steps, with up as positive.
    wheel: i32,
    /// Scrolling paused.
    wheel_end,
    /// Assistive technology typed or set a value.
    text: []const u8,
};

/// Plain keys that a focused control keeps for itself. `shortcut` leaves them alone.
pub const Keys = struct {
    /// Space and Enter.
    activate: bool = false,
    /// Arrows, paging, Home, End, Escape, Delete and Backspace.
    travel: bool = false,
    /// Everything, because the control takes text.
    text: bool = false,

    pub fn of(id: dvui.Id) Keys {
        return dvui.dataGet(null, id, "_totem_keys", Keys) orelse .{};
    }

    /// Say which keys a widget keeps, on every frame that it can have focus.
    pub fn set(id: dvui.Id, keys: Keys) void {
        dvui.dataSet(null, id, "_totem_keys", keys);
    }
};

pub const Init = struct {
    size: dvui.Size,
    disabled: bool = false,
    /// Take scrolling away from the page.
    wheel: bool = false,
    keys: Keys = .{ .activate = true },
    cursor: dvui.enums.Cursor = .hand,
};

const State = struct {
    down: bool = false,
    focused: bool = false,
    /// Focus came from the pointer, so there is no ring.
    quiet: bool = false,
    clicks: u8 = 0,
    clicked_at: i128 = 0,
    clicked: dvui.Point.Physical = .{},
    /// Set while the pointer scrolls over the control.
    travel: ?wheel.Travel = null,
};

const state_key = "_totem_control";

/// Whether a control got its focus from the pointer, and so shows no ring.
pub fn isQuiet(id: dvui.Id) bool {
    const state = dvui.dataGetPtr(null, id, state_key, State) orelse return false;
    return state.quiet;
}

/// Hide the ring of a control that gets the focus from code, or show it.
pub fn setQuiet(id: dvui.Id, quiet: bool) void {
    const state = dvui.dataGetPtr(null, id, state_key, State) orelse return;
    state.quiet = quiet;
}

/// How much of a disabled control remains visible.
pub const disabled_alpha = 0.44;

/// Whether the pointer is over a widget that shows it without being a control itself.
pub fn pointerInside(wd: *const dvui.WidgetData) bool {
    if (Layer.decorative()) return false;
    const mouse = dvui.currentWindow().mouse_pt;
    return wd.borderRectScale().r.contains(mouse) and dvui.clipGet().contains(mouse);
}

const double_click_ns = 500 * std.time.ns_per_ms;
const double_click_distance = 5;

pub const Control = struct {
    wd: dvui.WidgetData,
    options: Init,
    state: *State,
    hovered: bool = false,
    index: usize = 0,
    pending: ?Input = null,
    current: ?*dvui.Event = null,

    pub fn init(self: *Control, src: std.lang.SourceLocation, options: Init, opts: dvui.Options) void {
        const defaults: dvui.Options = .{ .role = .button, .min_size_content = options.size };
        self.* = .{ .wd = .init(src, .{}, defaults.override(opts)), .options = options, .state = undefined };
        self.wd.register();
        self.state = dvui.dataGetPtrDefault(null, self.wd.id, state_key, State, .{});
        if (options.disabled) {
            if (self.wd.accesskit_node()) |node| dvui.AccessKit.nodeSetDisabled(node);
            return;
        }
        Keys.set(self.wd.id, options.keys);
        dvui.tabIndexSet(self.wd.id, self.wd.options.tab_index, self.wd.borderRectScale().r);
        if (self.wd.accesskit_node()) |node| {
            dvui.AccessKit.nodeAddAction(node, dvui.AccessKit.Action.focus);
            dvui.AccessKit.nodeAddAction(node, dvui.AccessKit.Action.click);
        }
    }

    pub fn deinit(self: *Control) void {
        self.wd.minSizeSetAndRefresh();
        self.wd.minSizeReportToParent();
    }

    /// The next thing that happened to the control this frame.
    pub fn next(self: *Control) ?Input {
        if (self.pending) |input| {
            self.pending = null;
            return input;
        }
        if (self.options.disabled) return self.settle();
        const events = dvui.events();
        while (self.index < events.len) {
            const event = &events[self.index];
            self.index += 1;
            if (!dvui.eventMatchSimple(event, &self.wd)) continue;
            self.current = event;
            if (self.translate(event)) |input| {
                dvui.refresh(null, @src(), self.wd.id);
                return input;
            }
        }
        return self.settle();
    }

    /// Mark the event behind the last input as used, so that nothing else acts on it.
    pub fn consume(self: *Control) void {
        self.current.?.handle(@src(), &self.wd);
    }

    /// Handle everything as a push button would. Returns how the click was made.
    pub fn click(self: *Control) ?types.Source {
        var result: ?types.Source = null;
        while (self.next()) |input| switch (input) {
            .release => |pointer| if (self.contains(pointer)) {
                result = .pointer;
            },
            .key => |key| if (key.action == .down and key.matchBind("activate")) {
                self.consume();
                result = .keyboard;
            },
            else => {},
        };
        return result;
    }

    pub fn contains(self: *const Control, pointer: Pointer) bool {
        const size = self.wd.contentRect().size();
        return pointer.x >= 0 and pointer.y >= 0 and pointer.x < size.w and pointer.y < size.h;
    }

    pub fn focused(self: *const Control) bool {
        return !self.options.disabled and self.wd.id == dvui.focusedWidgetId();
    }

    /// Focused from the keyboard.
    pub fn ring(self: *const Control) bool {
        return self.focused() and !self.state.quiet;
    }

    pub fn pressed(self: *const Control) bool {
        return self.state.down and !self.options.disabled;
    }

    /// Under the pointer, with no stronger state to show.
    pub fn hot(self: *const Control) bool {
        return self.hovered and !self.pressed() and !self.ring();
    }

    /// The one-pixel ring that shows keyboard focus, just inside the control's edge.
    pub fn drawRing(self: *const Control, painter: *Painter, tone: types.Tone) void {
        if (!self.ring() or self.pressed()) return;
        const size = self.wd.contentRect().size();
        painter.border(0, 0, size.w, size.h, 1, theme.tone(tone));
    }

    fn translate(self: *Control, event: *dvui.Event) ?Input {
        switch (event.evt) {
            .mouse => |mouse| if (Layer.decorative()) return null else switch (mouse.action) {
                .focus => {
                    self.consume();
                    self.state.quiet = true;
                    dvui.focusWidget(self.wd.id, null, event.num);
                    return null;
                },
                .press => {
                    if (!mouse.button.pointer()) return null;
                    self.consume();
                    dvui.captureMouse(&self.wd, event.num);
                    self.state.down = true;
                    const now = dvui.frameTimeNS();
                    const near = mouse.p.diff(self.state.clicked).length() <= double_click_distance * self.wd.rectScale().s;
                    const again = now - self.state.clicked_at <= double_click_ns and near;
                    self.state.clicks = if (again) self.state.clicks +| 1 else 1;
                    self.state.clicked_at = now;
                    self.state.clicked = mouse.p;
                    return .{ .press = self.locate(mouse) };
                },
                .motion => {
                    if (!self.state.down or !dvui.captured(self.wd.id)) return null;
                    self.consume();
                    return .{ .drag = self.locate(mouse) };
                },
                .release => {
                    if (!mouse.button.pointer() or !dvui.captured(self.wd.id)) return null;
                    self.consume();
                    dvui.captureMouse(null, event.num);
                    self.state.down = false;
                    if (self.state.clicks == 2) {
                        self.state.clicks = 0;
                        self.pending = .double_click;
                    }
                    return .{ .release = self.locate(mouse) };
                },
                .wheel_x, .wheel_y => |distance| {
                    if (!self.options.wheel or mouse.mod.control()) return null;
                    self.consume();
                    dvui.timer(self.wd.id, wheel.settle_micros);
                    if (self.state.travel == null) self.state.travel = .{};
                    const steps = self.state.travel.?.add(distance);
                    return if (steps == 0) null else .{ .wheel = steps };
                },
                .position => {
                    self.hovered = true;
                    dvui.cursorSet(self.options.cursor);
                    return null;
                },
                else => return null,
            },
            .key => |key| {
                self.state.quiet = false;
                return if (key.action == .up) .{ .key_up = key } else .{ .key = key };
            },
            .text => |text| switch (text.action) {
                .value => |value| {
                    self.consume();
                    return .{ .text = value.txt };
                },
                .selection => return null,
            },
            else => return null,
        }
    }

    /// Things that show only once the frame's events are done.
    fn settle(self: *Control) ?Input {
        if (self.state.down and !dvui.captured(self.wd.id)) {
            self.state.down = false;
            return .cancel;
        }
        if (self.options.disabled and self.state.down) {
            dvui.captureMouse(null, 0);
            self.state.down = false;
            return .cancel;
        }
        if (self.state.travel != null and dvui.timerDone(self.wd.id)) {
            self.state.travel = null;
            return .wheel_end;
        }
        const has_focus = self.focused();
        if (self.state.focused != has_focus) {
            self.state.focused = has_focus;
            if (!has_focus) {
                self.state.quiet = false;
                return .blur;
            }
        }
        return null;
    }

    fn locate(self: *const Control, mouse: dvui.Event.Mouse) Pointer {
        const point = self.wd.contentRectScale().pointFromPhysical(mouse.p);
        return .{ .x = point.x, .y = point.y, .fine = mouse.mod.shift() };
    }
};

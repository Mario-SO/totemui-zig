//! A question that has to be answered before anything else in the window works again.
//!
//! It is a modal subwindow of its own, not DVUI's `floatingWindow` with `.modal`. That one always hides
//! its first frame and then fades in, centers itself only once, and drops the focus on a press beside
//! its children. A `<dialog>` appears at once, stays centered as the window changes, and keeps its focus.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const controls = @import("../kit/control.zig");
const layout = @import("../kit/layout.zig");
const text = @import("../kit/text.zig");
const wrap = @import("../internal/wrap.zig");
const Frame = @import("../internal/frame.zig").Frame;
const Painter = @import("../kit/pixels.zig").Painter;

pub const Tone = enum { neutral, danger };

pub const Reading = struct { title: []const u8, open: bool, tone: Tone };

pub const Props = struct {
    title: []const u8,
    /// Set it to show the dialog. Escape, the close button and a press outside clear it.
    open: *bool,
    tone: Tone = .neutral,
    /// Buttons along the bottom.
    actions: ?types.Region(Reading) = null,
    /// Narrower in a window without room for it.
    width: f32 = 340,
    regions: types.Regions(Reading) = .{},
};

/// Room that stays free around the dialog, both sides together.
const clearance = 24;

/// Open a dialog over the whole window, or return null while it is closed. Whatever is drawn before
/// `deinit` goes inside it, in a column. Call this on every frame, also while the dialog is closed,
/// so that it can give the focus back to what opened it:
///
///     if (totemui.dialog(@src(), .{ .title = "CLEAR THE LOG", .open = &asking }, .{})) |dialog| {
///         defer dialog.deinit();
///         dvui.label(@src(), "All entries will be removed.", .{}, .{});
///     }
///
/// The close button has the focus at first. To start elsewhere, call `dvui.focusWidget` for a child
/// when `first` is true. The options that place a widget have no effect on a dialog.
pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) ?*Dialog {
    const id = dvui.parentGet().extendId(src, opts.idExtra());
    const state = dvui.dataGetPtrDefault(null, id, "_dialog", State, .{});
    if (!props.open.*) {
        state.restore();
        return null;
    }
    const dialog = dvui.widgetAlloc(Dialog);
    dialog.init(src, props, state, opts);
    return dialog;
}

const State = struct {
    shown: bool = false,
    /// What had the focus before.
    window: dvui.Id = .zero,
    widget: ?dvui.Id = null,
    /// The user last used the pointer, so what gets the focus shows no ring.
    quiet: bool = false,
    pressed_outside: bool = false,
    /// Whether there are children, which need padding around them.
    filled: bool = true,
    scroll: dvui.ScrollInfo = .{ .horizontal = .auto },

    fn restore(state: *State) void {
        if (!state.shown) return;
        const window = state.window;
        const widget = state.widget;
        const quiet = state.quiet;
        state.* = .{};
        if (dvui.currentWindow().subwindows.get(window) == null) return;
        dvui.focusSubwindow(window, null);
        dvui.focusWidget(widget, window, null);
        if (widget) |id| controls.setQuiet(id, quiet);
    }
};

pub const Dialog = struct {
    props: Props,
    state: *State,
    /// The dialog has just opened.
    first: bool,
    wd: dvui.WidgetData,
    scroll: *dvui.ScrollAreaWidget,
    frame: Frame(Reading),
    box: *layout.Flex,
    content: *layout.Flex,
    before: Before,

    /// The window's state outside the dialog.
    const Before = struct {
        ftb: dvui.RenderFrontToBack,
        window: dvui.subwindowCurrentSetReturn,
        clip: dvui.Rect.Physical,
        scroll: ?*dvui.ScrollContainerWidget,
        focus: dvui.Id,
        alpha: f32,
    };

    fn init(self: *Dialog, src: std.lang.SourceLocation, props: Props, state: *State, opts: dvui.Options) void {
        self.props = props;
        self.state = state;
        self.first = !state.shown;
        if (self.first) {
            state.shown = true;
            state.window = dvui.focusedSubwindowId();
            state.widget = dvui.focusedWidgetId();
            state.quiet = if (state.widget) |id| controls.isQuiet(id) else false;
        }

        const window = dvui.windowRect();
        const width = @max(0, @min(props.width, window.w - clearance));
        const height = @max(0, @min(state.scroll.virtual_size.h, window.h - clearance));
        self.wd = .init(src, .{ .subwindow = true }, .{
            .id_extra = opts.id_extra,
            .name = opts.name orelse "Dialog",
            .tag = opts.tag,
            .data_out = opts.data_out,
            .role = opts.role orelse .dialog,
            .label = opts.label orelse .{ .text = props.title },
            .rect = .{
                .x = @round((window.w - width) / 2),
                .y = @round((window.h - height) / 2),
                .w = width,
                .h = height,
            },
        });
        self.wd.register();
        if (self.wd.accesskit_node()) |node| dvui.AccessKit.nodeSetModal(node);
        dvui.parentSet(self.widget());
        self.openWindow();

        self.scroll = dvui.scrollArea(@src(), .{
            .scroll_info = &state.scroll,
            .vertical_bar = .auto_overlay,
            .horizontal_bar = .auto_overlay,
        }, .{ .role = .none, .background = false, .expand = .both });
        self.frame = .init(@src(), "Dialog frame", props.regions, self.reading(), .{ .expand = .horizontal });
        self.box = layout.column(@src(), .{}, .{ .expand = .horizontal, .padding = .all(1) });
        const tone = theme.tone(if (props.tone == .danger) .red else .paper);
        const size = self.box.wd.borderRect().size();
        var painter: Painter = .init(self.box.wd.borderRectScale());
        painter.rect(0, 0, size.w, size.h, theme.current().ink);
        painter.border(0, 0, size.w, size.h, 1, tone);
        painter.finish();
        self.drawTitle(tone);
        self.content = layout.column(@src(), .{}, .{
            .expand = .horizontal,
            .padding = if (state.filled) .{ .x = 10, .y = 12, .w = 10, .h = 12 } else .{},
        });
    }

    /// Become a modal subwindow, over a backdrop that covers all others.
    fn openWindow(self: *Dialog) void {
        const rs = self.wd.rectScale();
        self.before.ftb.initReset();
        self.before.window = dvui.subwindowCurrentSet(self.wd.id, .cast(self.wd.rect));
        dvui.subwindowAdd(self.wd.id, self.wd.rect, rs.r, true, null, true);
        self.before.clip = dvui.clipGet();
        dvui.clipSet(dvui.windowRectPixels());
        self.before.scroll = dvui.ScrollContainerWidget.scrollSet(null);
        self.before.focus = dvui.lastFocusedIdInFrame();
        self.before.alpha = dvui.currentWindow().alpha;
        dvui.alphaSet(1);
        if (self.first) dvui.focusSubwindow(self.wd.id, null);

        const window = dvui.windowRect();
        var painter: Painter = .init(dvui.windowRectScale());
        painter.rect(0, 0, window.w, window.h, theme.current().ink.opacity(0.8));
        painter.finish();
    }

    fn drawTitle(self: *Dialog, tone: dvui.Color) void {
        const bar = layout.row(@src(), .{ .cross = .center }, .{ .expand = .horizontal });
        defer bar.deinit();
        const size = bar.wd.borderRect().size();
        var painter: Painter = .init(bar.wd.borderRectScale());
        painter.rect(0, 0, size.w, size.h, tone);
        painter.finish();
        wrap.draw(@src(), self.props.title, .{ .color = theme.current().ink }, .{
            .role = .heading,
            .padding = pad,
        });
        self.drawClose();
    }

    const pad: dvui.Rect = .{ .x = 8, .y = 4, .w = 8, .h = 2 };

    fn drawClose(self: *Dialog) void {
        const cross = "×";
        const size = (dvui.Size{ .w = text.body.width(cross), .h = 13 }).pad(pad);
        const tag = if (self.wd.options.tag) |tag| dvui.currentWindow().arena().print("{s} close", .{tag}) catch null else null;
        var control: controls.Control = undefined;
        control.init(@src(), .{ .size = size }, .{ .name = "Dialog close", .label = .{ .text = "Close" }, .tag = tag });
        defer control.deinit();
        if (self.first) {
            dvui.focusWidget(control.wd.id, null, null);
            controls.setQuiet(control.wd.id, self.state.quiet);
        }
        if (control.click() != null) self.props.open.* = false;

        const tokens = theme.current();
        const rs = control.wd.contentRectScale();
        var painter: Painter = .init(rs);
        if (control.hovered) painter.rect(0, 0, size.w, size.h, tokens.ink);
        if (control.ring()) painter.border(2, 2, size.w - 4, size.h - 4, 1, tokens.ink);
        painter.finish();
        text.paint(rs, cross, pad.x, pad.y, .{ .color = if (control.hovered) tokens.paper else tokens.ink });
    }

    fn reading(self: *const Dialog) Reading {
        return .{ .title = self.props.title, .open = self.props.open.*, .tone = self.props.tone };
    }

    pub fn deinit(self: *Dialog) void {
        defer if (dvui.widgetIsAllocated(self)) dvui.widgetFree(self);
        const state = self.state;
        const filled = self.content.lines[0].children > 0;
        if (filled != state.filled) dvui.refresh(null, @src(), self.wd.id);
        state.filled = filled;
        self.content.deinit();
        if (self.props.actions) |actions| {
            const row = layout.row(@src(), .{ .gap = 6, .line_gap = 6, .justify = .end, .wrap = true }, .{
                .expand = .horizontal,
                .padding = .{ .x = 6, .w = 6, .h = 8 },
            });
            defer row.deinit();
            actions.draw(self.reading());
        }
        self.box.deinit();
        self.frame.reading = self.reading();
        self.frame.deinit();
        self.scroll.deinit();
        self.handle();

        self.wd.minSizeSetAndRefresh();
        dvui.parentReset(self.wd.id, self.wd.parent);
        dvui.currentWindow().last_focused_id_this_frame = self.before.focus;
        dvui.alphaSet(self.before.alpha);
        _ = dvui.ScrollContainerWidget.scrollSet(self.before.scroll);
        _ = dvui.subwindowCurrentSet(self.before.window.id, self.before.window.rect);
        dvui.clipSet(self.before.clip);
        self.before.ftb.deinit();
        if (self.props.open.*) return;
        state.restore();
        dvui.refresh(null, @src(), self.wd.id);
    }

    /// What the children left: Escape, and the pointer on the backdrop or on nothing in particular.
    fn handle(self: *Dialog) void {
        const box = self.wd.rectScale().r;
        for (dvui.events()) |*event| switch (event.evt) {
            .key => |key| {
                if (dvui.focusedSubwindowId() != self.wd.id or key.action != .down) continue;
                self.state.quiet = false;
                if (event.handled or key.code != .escape) continue;
                event.handle(@src(), &self.wd);
                self.props.open.* = false;
            },
            .mouse => |mouse| {
                if (mouse.floating_win != self.wd.id) continue;
                const press = mouse.action == .press and mouse.button.pointer();
                if (press) self.state.quiet = true;
                if (event.handled) continue;
                // Leaves the focus where it is, unlike a press on the page.
                if (mouse.action != .position) event.handle(@src(), &self.wd);
                const outside = !box.contains(mouse.p);
                if (press) self.state.pressed_outside = outside;
                if (mouse.action != .release or !mouse.button.pointer()) continue;
                // Closing on the press would leave its release to the page behind.
                if (self.state.pressed_outside and outside) self.props.open.* = false;
                self.state.pressed_outside = false;
            },
            else => {},
        };
    }

    pub fn widget(self: *Dialog) dvui.Widget {
        return .init(self, data, rectFor, screenRectScale, minSizeForChild);
    }

    pub fn data(self: *Dialog) *dvui.WidgetData {
        return self.wd.validate();
    }

    pub fn rectFor(self: *Dialog, _: dvui.Id, min: dvui.Size, expand: dvui.Options.Expand, gravity: dvui.Options.Gravity) dvui.Rect {
        return dvui.placeIn(self.wd.contentRect().justSize(), min, expand, gravity);
    }

    pub fn screenRectScale(self: *Dialog, rect: dvui.Rect) dvui.RectScale {
        return self.wd.contentRectScale().rectToRectScale(rect);
    }

    pub fn minSizeForChild(self: *Dialog, size: dvui.Size) void {
        self.wd.minSizeMax(self.wd.options.padSize(size));
    }
};

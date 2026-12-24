//! One line of editable text, with the look of a browser's input.
//!
//! DVUI's `TextEntryWidget` does the editing: the selection, the clipboard, words, input methods and
//! assistive technology. Its painting is antialiased and sized by its own metrics, so this lays its
//! text out unseen, which it needs for the pointer and the caret, and paints a line of our own.
//!
//!     var entry: Entry = undefined;
//!     entry.init(@src(), .{ .storage = storage }, .{ .rect = .{ .w = 174, .h = 13 } });
//!     defer entry.deinit();
//!     while (entry.next()) |key| if (mine(key)) entry.consume();
//!     entry.arrange();
//!     // The selection and the caret are known here. Paint what goes behind the text, then:
//!     entry.paint(.{});
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const text = @import("../kit/text.zig");
const Layer = @import("../parallax.zig").Layer;
const Keys = @import("../kit/control.zig").Keys;
const Painter = @import("../kit/pixels.zig").Painter;

const TextEntryWidget = dvui.TextEntryWidget;

/// Where the text lives.
pub const Storage = union(enum) {
    /// The text ends at the first zero, or fills the buffer. Typing stops when it is full.
    buffer: []u8,
    /// Grows as needed.
    list: struct {
        items: *std.ArrayList(u8),
        allocator: std.mem.Allocator,
        /// The most bytes it takes.
        limit: usize = 10_000,
    },

    pub fn contents(storage: Storage) []const u8 {
        return switch (storage) {
            .buffer => |buffer| std.mem.sliceTo(buffer, 0),
            .list => |list| list.items.items,
        };
    }

    fn option(storage: Storage) TextEntryWidget.InitOptions.TextOption {
        return switch (storage) {
            .buffer => |buffer| .{ .buffer = buffer },
            .list => |list| .{ .array_list = .{
                .backing = list.items,
                .allocator = list.allocator,
                .limit = list.limit,
            } },
        };
    }
};

pub const Init = struct {
    storage: Storage,
    disabled: bool = false,
    /// Shown while there is no text.
    placeholder: []const u8 = "",
};

pub const Style = struct {
    color: ?dvui.Color = null,
    caret: types.Tone = .blue,
};

/// Bytes of the text. Both are the same when only the caret shows.
pub const Selection = struct {
    start: usize = 0,
    end: usize = 0,

    pub fn empty(selection: Selection) bool {
        return selection.start == selection.end;
    }
};

/// Height of the text, the caret and the selection.
pub const line = 13;
/// The caret after the last character needs a pixel of its own.
const caret_width = 1;

const State = struct {
    focused: bool = false,
    /// The pointer brought the focus.
    clicked: bool = false,
    /// An input method is still composing, so its keys are not ours.
    composing: bool = false,
};

pub const Entry = struct {
    widget: TextEntryWidget,
    options: Init,
    state: *State,
    /// Focus left the entry since the previous frame.
    blurred: bool = false,
    index: usize = 0,
    given: ?*dvui.Event = null,

    pub fn init(self: *Entry, src: std.lang.SourceLocation, options: Init, opts: dvui.Options) void {
        const plain: dvui.Options = .{
            .margin = .{},
            .border = .{},
            .padding = .{ .w = caret_width },
            .corners = .square,
            .background = false,
            .min_size_content = .{ .w = 0, .h = line },
            .font = lineFont(),
        };
        var placed = plain.override(opts);
        if (options.disabled) placed.tab_index = 0;
        self.* = .{ .widget = undefined, .options = options, .state = undefined };
        self.widget.init(src, .{ .text = options.storage.option() }, placed);
        const wd = self.widget.data();
        self.state = dvui.dataGetPtrDefault(null, wd.id, "_entry", State, .{});
        if (Layer.decorative()) self.widget.scroll.scroll.?.init_opts.process_events_after = false;
        // This one is only for the cursor of the pointer.
        if (options.disabled or Layer.decorative()) self.widget.textLayout.process_events_in_deinit = false;
        if (options.disabled) {
            if (self.focused()) dvui.focusWidget(null, null, null);
            if (wd.accesskit_node()) |node| dvui.AccessKit.nodeSetDisabled(node);
        } else Keys.set(wd.id, .{ .text = true });
        if (options.placeholder.len > 0) if (wd.accesskit_node()) |node| {
            dvui.AccessKit.nodeSetPlaceholderWithLength(node, options.placeholder.ptr, options.placeholder.len);
        };
    }

    pub fn deinit(self: *Entry) void {
        self.widget.deinit();
    }

    /// The next key that goes down or repeats, before the text reacts to it. Everything else that
    /// happens is taken care of on the way.
    pub fn next(self: *Entry) ?dvui.Event.Key {
        if (self.given) |event| {
            self.given = null;
            if (!event.handled) self.widget.processEvent(event);
        }
        if (self.options.disabled) return null;
        const events = dvui.events();
        while (self.index < events.len) {
            const event = &events[self.index];
            self.index += 1;
            if (!self.widget.matchEvent(event)) continue;
            switch (event.evt) {
                .key => |key| if (key.action != .up and !self.state.composing) {
                    self.given = event;
                    return key;
                },
                .text => |change| switch (change.action) {
                    .value => |value| self.state.composing = value.selected and value.txt.len > 0,
                    .selection => {},
                },
                .mouse => |mouse| {
                    if (Layer.decorative()) continue;
                    if (mouse.action == .focus) self.state.clicked = true;
                },
                else => {},
            }
            self.widget.processEvent(event);
        }
        return null;
    }

    /// Mark the last key as used, so that the text does not react to it.
    pub fn consume(self: *Entry) void {
        self.given.?.handle(@src(), self.widget.data());
    }

    /// Take the keyboard and leave the caret where it was, as a click on an input's label does.
    pub fn focus(self: *Entry, event_num: ?u16) void {
        self.state.clicked = true;
        dvui.focusWidget(self.widget.data().id, null, event_num);
    }

    pub fn focused(self: *Entry) bool {
        return self.widget.data().id == dvui.focusedWidgetId();
    }

    /// The pointer is down on the text.
    pub fn pressed(self: *Entry) bool {
        return dvui.captured(self.widget.textLayout.data().id);
    }

    /// Whether the text was edited this frame.
    pub fn changed(self: *const Entry) bool {
        return self.widget.text_changed;
    }

    pub fn contents(self: *const Entry) []const u8 {
        return self.widget.textGet();
    }

    pub fn selection(self: *Entry) Selection {
        const bytes = self.widget.textLayout.selectionGet(self.widget.len);
        return .{ .start = bytes.start, .end = bytes.end };
    }

    /// Lay the text out, which settles the selection and the caret. Call it after the events.
    pub fn arrange(self: *Entry) void {
        const has_focus = self.focused();
        const had_focus = self.state.focused;
        // Tab selects everything, so that typing replaces it. A click only places the caret.
        if (has_focus and !had_focus and !self.state.clicked) self.widget.textLayout.selection.selectAll();
        self.blurred = had_focus and !has_focus;
        self.state.focused = has_focus;
        self.state.clicked = false;
        if (!has_focus) self.state.composing = false;

        const window = dvui.currentWindow();
        const color = window.theme.text_select;
        window.theme.text_select = .transparent;
        defer window.theme.text_select = color;
        const unseen = self.widget.data().options.strip().override(.{ .color_text = .{ .color = .transparent } });
        self.widget.drawBeforeText();
        if (dvui.accesskit_enabled) window.accesskit.text_run_parent = self.widget.data().id;
        self.widget.textLayout.addText(self.contents(), unseen);
        self.widget.textLayout.addTextDone(unseen);
        dvui.clipSet(self.widget.prevClip);
    }

    pub fn paint(self: *Entry, style: Style) void {
        // The caret may sit past the end of the text, but not of the entry.
        dvui.clipSet(self.widget.scrollClip);
        defer dvui.clipSet(self.widget.prevClip);
        const rs = self.widget.textLayout.data().contentRectScale();
        const color = style.color orelse theme.tone(.paper);
        const string = self.contents();
        const chosen = self.selection();
        // The input's text shares its baseline with a Label beside it.
        const dy = 1;
        if (string.len == 0) {
            text.paint(rs, self.options.placeholder, 0, 0, .{ .color = theme.tone(.muted), .dy = dy });
        }
        if (!self.focused() or chosen.empty()) {
            text.paint(rs, string, 0, 0, .{ .color = color, .dy = dy });
            if (!self.focused()) return;
            var painter: Painter = .init(rs);
            const x = self.widget.textLayout.cursor_rect.x;
            painter.rect(x, 0, caret_width, line, theme.tone(style.caret));
            painter.finish();
            return;
        }
        const left = text.body.width(string[0..chosen.start]);
        const right = left + text.body.width(string[chosen.start..chosen.end]);
        var painter: Painter = .init(rs);
        painter.rect(left, 0, right - left, line, theme.tone(.blue));
        painter.finish();
        text.paint(rs, string[0..chosen.start], 0, 0, .{ .color = color, .dy = dy });
        text.paint(rs, string[chosen.start..chosen.end], left, 0, .{ .color = theme.current().ink, .dy = dy });
        text.paint(rs, string[chosen.end..], right, 0, .{ .color = color, .dy = dy });
    }
};

/// The body font with DVUI's line exactly as high as ours, so that nothing scrolls up or down.
fn lineFont() dvui.Font {
    const font = text.body.font();
    return font.withLineHeight(line / font.textHeight());
}

test "storage ends at its first zero" {
    var buffer: [8]u8 = @splat(0);
    @memcpy(buffer[0..2], "GO");
    try std.testing.expectEqualStrings("GO", (Storage{ .buffer = &buffer }).contents());
    @memcpy(&buffer, "FULLFULL");
    try std.testing.expectEqualStrings("FULLFULL", (Storage{ .buffer = &buffer }).contents());
}

//! A line of text, and whether it is being written.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const binding = @import("../readouts/binding.zig");
const controls = @import("../kit/control.zig");
const counter = @import("../readouts/counter.zig");
const entries = @import("../internal/entry.zig");
const frames = @import("../internal/frame.zig");
const label = @import("../readouts/label.zig");
const layout = @import("../kit/layout.zig");
const meter = @import("../readouts/meter.zig");
const part = @import("../internal/part.zig");
const text = @import("../kit/text.zig");
const time = @import("../readouts/time.zig");
const Layer = @import("../parallax.zig").Layer;
const Painter = @import("../kit/pixels.zig").Painter;

pub const Status = enum {
    ready,
    /// It has the keyboard, and nothing is selected.
    draft,
    locked,

    fn word(status: Status) []const u8 {
        return switch (status) {
            .ready => "READY",
            .draft => "DRAFT",
            .locked => "LOCKED",
        };
    }

    fn tone(status: Status) types.Tone {
        return switch (status) {
            .ready => .blue,
            .draft => .pink,
            .locked => .muted,
        };
    }
};

pub const Reading = struct {
    label: []const u8,
    value: []const u8,
    disabled: bool,
    status: Status,
};

pub const Storage = entries.Storage;
pub const Selection = entries.Selection;
pub const LabelProps = types.Owned(label.Props, &.{"text"});

pub const Om = struct {
    label: types.Part(Reading, LabelProps) = .off,
    shortcut: types.Part(Reading, binding.Props) = .off,
    token_count: types.Part(Reading, counter.Props) = .off,
    mode: types.Caption(Reading, label.Props) = .off,
    /// How much of a limit the text takes.
    budget: types.Part(Reading, meter.Props) = .off,
    /// Where the text goes.
    target: types.Caption(Reading, label.Props) = .off,
    last_submission: types.Part(Reading, time.Props) = .off,
    trace: ?types.Region(Reading) = null,
};

pub const Props = struct {
    label: []const u8,
    /// The input edits this text in place. A buffer is also its maximum length.
    value: Storage,
    disabled: bool = false,
    /// Shown while there is no text.
    placeholder: []const u8 = "",
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Result = struct {
    /// The text was edited this frame.
    changed: bool,
    /// Enter was pressed, or focus left, after an edit. The value is a slice of your storage.
    commit: ?types.Commit([]const u8),
    /// Enter was pressed, whether the text changed or not. In a browser this submits the form.
    submitted: bool,
    /// What is selected, in bytes. It is empty where the caret stands.
    selection: Selection,
    selection_changed: bool,
    reading: Reading,
};

const width = 248;
const height = 35;
/// Border and padding.
const rim = 11;
const gap = 12;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    // The regions ahead of the input show what it showed last.
    const id = frames.idOf(src, opts);
    const last = dvui.dataGet(null, id, "_status", Status) orelse .ready;
    var reading: Reading = .{
        .label = props.label,
        .value = props.value.contents(),
        .disabled = props.disabled,
        .status = if (props.disabled) .locked else if (last == .locked) .ready else last,
    };
    const om = props.om;
    var frame: frames.Frame(Reading) = .init(src, "TextInput", props.regions, reading, frames.outside(opts));
    defer frame.deinit();
    const stack = layout.column(@src(), .{ .gap = 8 }, .{});
    defer stack.deinit();

    var result: Result = undefined;
    {
        const block = layout.column(@src(), .{ .gap = 8 }, .{});
        defer block.deinit();
        if (part.resolve(om.label, reading)) |shown| {
            var titled = types.complete(label.Props, shown, .{ .text = props.label });
            titled.tone = shown.tone orelse .muted;
            label.draw(@src(), titled, .{});
        }
        result = drawField(@src(), props, &block.wd, frames.inside(opts, props.label));
    }
    reading = result.reading;
    frame.reading = reading;
    dvui.dataSet(null, id, "_status", reading.status);

    if (part.resolve(om.token_count, reading)) |shown| {
        const row = layout.row(@src(), .{ .gap = 6, .cross = .center }, .{});
        defer row.deinit();
        counter.draw(@src(), shown, .{});
        label.draw(@src(), .{ .text = "TOK", .tone = .muted }, .{});
    }
    if (part.resolve(om.budget, reading)) |shown| {
        var budget = shown;
        budget.om.scale = budget.om.scale orelse .off;
        meter.draw(@src(), budget, .{});
    }
    part.titled(@src(), "MODE", om.mode, reading, .green);
    part.titled(@src(), "TO", om.target, reading, .paper);
    if (part.resolve(om.shortcut, reading)) |shown| binding.draw(@src(), shown, .{});
    if (part.resolve(om.last_submission, reading)) |shown| {
        const row = layout.row(@src(), .{ .gap = 6, .cross = .center }, .{});
        defer row.deinit();
        label.draw(@src(), .{ .text = "SENT", .tone = .muted }, .{});
        time.draw(@src(), shown, .{});
    }
    if (om.trace) |region| region.draw(reading);
    return result;
}

/// The bordered field: the text, and its status at the end. `block` also holds the label, and a
/// click anywhere on it reaches the text.
fn drawField(src: std.lang.SourceLocation, props: Props, block: *dvui.WidgetData, opts: dvui.Options) Result {
    const field = layout.row(src, .{ .justify = .end }, .{
        .min_size_content = .{ .w = width - 2 * rim, .h = entries.line },
        .padding = .all(rim),
    });
    defer field.deinit();
    const last = dvui.dataGetPtrDefault(null, field.wd.id, "_selection", Selection, .{});
    // The text gives way to the status. READY and DRAFT are equally wide.
    const status: Status = if (props.disabled) .locked else .ready;
    const word_width = text.body.width(status.word());

    const before = dvui.currentWindow().arena().dupe(u8, props.value.contents()) catch "";
    var entry: entries.Entry = undefined;
    const placed: dvui.Options = .{ .rect = .{ .w = width - 2 * rim - gap - word_width, .h = entries.line } };
    entry.init(@src(), .{
        .storage = props.value,
        .disabled = props.disabled,
        .placeholder = props.placeholder,
    }, placed.override(opts));
    var submitted = false;
    while (entry.next()) |key| {
        const enter = key.code == .enter or key.code == .kp_enter;
        if (enter and key.action == .down) submitted = true;
    }
    const hovered = if (props.disabled) false else claim(&entry, block, &field.wd);
    entry.arrange();

    const id = entry.widget.data().id;
    const focused = entry.focused();
    const changed = entry.changed();
    // DVUI forgets what a frame does not ask for, so this looks on every one of them.
    const editing = dvui.dataGetSlice(null, id, "_committed", []u8) != null;
    if (changed and !editing) dvui.dataSetSlice(null, id, "_committed", before);
    const commit = if (submitted or entry.blurred) settle(id, props, entry.contents()) else null;
    const selection = entry.selection();
    const reading: Reading = .{
        .label = props.label,
        .value = entry.contents(),
        .disabled = props.disabled,
        .status = if (props.disabled) .locked else if (focused and selection.empty()) .draft else .ready,
    };

    const alpha = dvui.alpha(if (props.disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);
    const tokens = theme.current();
    const hot = hovered and !focused;
    var painter: Painter = .init(field.wd.borderRectScale());
    painter.rect(0, 0, width, height, if (hot or reading.status == .draft) tokens.panel else tokens.ink);
    painter.border(0, 0, width, height, 1, if (focused) tokens.blue else if (hot) tokens.muted else tokens.line);
    painter.finish();
    entry.paint(.{});
    entry.deinit();
    if (hovered) dvui.cursorSet(.ibeam);
    label.draw(@src(), .{ .text = reading.status.word(), .tone = reading.status.tone() }, .{});

    defer last.* = selection;
    return .{
        .changed = changed,
        .commit = commit,
        .submitted = submitted,
        .selection = selection,
        .selection_changed = !std.meta.eql(last.*, selection),
        .reading = reading,
    };
}

/// Send clicks on the label and on the edge of the field to the text. Returns whether the pointer is
/// over the field.
fn claim(entry: *entries.Entry, block: *dvui.WidgetData, field: *dvui.WidgetData) bool {
    if (Layer.decorative()) return false;
    // The entry clips to itself, and events outside of the clip match nothing.
    const clip = dvui.clipGet();
    dvui.clipSet(entry.widget.prevClip);
    defer dvui.clipSet(clip);
    var hovered = false;
    for (dvui.events()) |*event| {
        if (event.evt != .mouse or !dvui.eventMatchSimple(event, block)) continue;
        const mouse = event.evt.mouse;
        switch (mouse.action) {
            .position => hovered = field.borderRectScale().r.contains(mouse.p),
            .focus => {
                event.handle(@src(), block);
                entry.focus(event.num);
            },
            else => {},
        }
    }
    return hovered;
}

/// End an edit. It counts only if the text is another one than before.
fn settle(id: dvui.Id, props: Props, now: []const u8) ?types.Commit([]const u8) {
    const before = dvui.dataGetSlice(null, id, "_committed", []u8) orelse return null;
    defer dvui.dataRemove(null, id, "_committed");
    if (props.disabled or std.mem.eql(u8, before, now)) return null;
    return .{ .value = now, .source = .text };
}

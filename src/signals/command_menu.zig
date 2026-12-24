//! A field that finds commands by name and runs them.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const binding = @import("../readouts/binding.zig");
const controls = @import("../kit/control.zig");
const entries = @import("../internal/entry.zig");
const frames = @import("../internal/frame.zig");
const identity = @import("../internal/identity.zig");
const layout = @import("../kit/layout.zig");
const pick = @import("../internal/pick.zig");
const text = @import("../kit/text.zig");
const pixels = @import("../kit/pixels.zig");
const Layer = @import("../parallax.zig").Layer;
const Painter = pixels.Painter;
const lower = @import("../internal/fold.zig").lower;

pub const Command = struct {
    id: []const u8,
    label: []const u8,
    group: ?[]const u8 = null,
    /// More words to find it by.
    keywords: []const u8 = "",
    /// Shown at the end of the row. Pair it with `totemui.shortcut` to make it work.
    keys: []const []const u8 = &.{},
    face: types.Face = .blue,
    disabled: bool = false,
};

/// The query and the matches live until the end of the frame.
pub const Reading = struct {
    query: []const u8,
    /// Best match first.
    matches: []const Command,
    active: ?Command,
    disabled: bool,
};

pub const Props = struct {
    label: []const u8,
    commands: []const Command,
    placeholder: []const u8 = "TYPE A COMMAND",
    /// What to show when nothing matches.
    empty: []const u8 = "NO MATCH",
    /// Visible rows. The rest scroll.
    rows: usize = 8,
    /// Null fills the width that the parent gives.
    width: ?f32 = 280,
    disabled: bool = false,
    /// Take the keyboard when the menu appears.
    auto_focus: bool = false,
    regions: types.Regions(Reading) = .{},
};

pub const Result = struct {
    /// The id of the command that was run this frame.
    selected: ?[]const u8,
    reading: Reading,
};

const State = struct {
    query: [256]u8 = @splat(0),
    /// Counts the commands that can be run.
    index: usize = 0,
    scroll: dvui.ScrollInfo = .{ .vertical = .given },
    /// The selection to scroll to has changed.
    follow: bool = false,
};

const padding = 8;
const field_height = 27;
const row_height = 22;
const group_height = 21;
const prompt_width = 14;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    var outside = frames.outside(opts);
    if (props.width == null and outside.expand == null) outside.expand = .horizontal;
    const across: dvui.Options = .{ .expand = outside.expand };
    var before: Reading = .{ .query = "", .matches = &.{}, .active = null, .disabled = props.disabled };
    const owner = frames.idOf(src, opts);
    if (props.regions.any()) {
        // The regions ahead of the menu show what it showed last.
        if (dvui.dataGetPtr(null, owner, "_menu", State)) |state| {
            before = read(props, std.mem.sliceTo(&state.query, 0), listFor(props, state), state.index);
        }
    }
    var frame: frames.Frame(Reading) = .init(src, "CommandMenu", props.regions, before, outside);
    defer frame.deinit();
    const state = dvui.dataGetPtrDefault(null, owner, "_menu", State, .{});

    const alpha = dvui.alpha(if (props.disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);
    const box = layout.column(@src(), .{}, across.override(.{
        .padding = .all(1),
        .min_size_content = if (props.width) |width| .{ .w = width - 2 } else null,
        .max_size_content = if (props.width) |width| .width(width - 2) else null,
    }));
    defer box.deinit();
    const width = box.wd.contentRect().w;

    var painter: Painter = .init(box.wd.borderRectScale());
    const tokens = theme.current();
    const area = box.wd.borderRect().size();
    painter.rect(0, 0, area.w, area.h, tokens.ink);
    painter.rect(1, 1 + field_height, width, 1, tokens.line);
    painter.finish();

    const inside = frames.inside(opts, props.label);
    const field = drawField(@src(), props, state, width, inside);
    painter.border(0, 0, area.w, area.h, 1, if (props.disabled)
        tokens.line
    else if (field.pressed)
        tokens.pink
    else if (field.focused)
        tokens.blue
    else if (controls.pointerInside(&box.wd))
        tokens.muted
    else
        tokens.line);
    painter.finish();

    const list = drawList(@src(), props, field.listed, state, width);
    if (dvui.accesskit_enabled) if (field.node) |node| {
        dvui.AccessKit.nodeSetExpanded(node, field.listed.found.len > 0);
        if (list.active) |id| dvui.AccessKit.nodeSetActiveDescendant(node, id.asU64());
        dvui.AccessKit.nodePushControlled(node, list.id.asU64());
    };
    if (field.listed.found.len == 0) {
        const line: dvui.Options = .{
            .role = .status,
            .label = .{ .text = props.empty },
            .padding = .{ .x = padding, .y = 6, .w = padding, .h = 4 },
        };
        text.draw(@src(), props.empty, .{ .color = tokens.muted }, line);
    }

    const reading = read(props, field.query, field.listed, state.index);
    frame.reading = reading;
    const run = field.run or list.clicked;
    const command = if (run) reading.active else null;
    if (command != null) {
        state.query = @splat(0);
        state.index = 0;
        state.follow = true;
        dvui.refresh(null, @src(), owner);
    }
    return .{ .selected = if (command) |chosen| chosen.id else null, .reading = reading };
}

fn listFor(props: Props, state: *const State) Order {
    const query = std.mem.sliceTo(&state.query, 0);
    return search(dvui.currentWindow().arena(), props.commands, query) catch .{ .commands = props.commands };
}

fn read(props: Props, query: []const u8, listed: Order, index: usize) Reading {
    const matches: []Command = dvui.currentWindow().arena().alloc(Command, listed.found.len) catch &.{};
    for (matches, listed.found[0..matches.len]) |*command, found| command.* = props.commands[found.command];
    return .{
        .query = query,
        .matches = matches,
        .active = if (listed.at(index)) |command| props.commands[command] else null,
        .disabled = props.disabled,
    };
}

const Field = struct {
    listed: Order,
    query: []const u8,
    run: bool,
    focused: bool,
    pressed: bool,
    node: ?*dvui.AccessKit.Node,
};

/// The prompt and the query. The arrows and Enter act on the list.
fn drawField(src: std.lang.SourceLocation, props: Props, state: *State, width: f32, opts: dvui.Options) Field {
    const field = layout.row(src, .{}, .{
        .padding = .{ .x = padding, .y = 7, .w = padding, .h = 1 },
        .min_size_content = .{ .w = 0, .h = field_height + 1 - 8 },
        .expand = .horizontal,
    });
    defer field.deinit();
    text.draw(@src(), ">", .{ .color = theme.tone(.pink) }, .{ .role = .none });

    var entry: entries.Entry = undefined;
    const placed: dvui.Options = .{
        .role = .editable_combo_box,
        .rect = .{ .x = prompt_width, .w = @max(0, width - 2 * padding - prompt_width), .h = entries.line },
    };
    entry.init(@src(), .{
        .storage = .{ .buffer = &state.query },
        .disabled = props.disabled,
        .placeholder = props.placeholder,
    }, placed.override(opts));
    const wd = entry.widget.data();
    if (props.auto_focus and !props.disabled and dvui.firstFrame(wd.id)) entry.focus(null);

    // Typing changes the list under the keys that follow in the same frame. The entry only knows that
    // it did so at some point, and an arrow since then must not start over.
    const arena = dvui.currentWindow().arena();
    var listed = listFor(props, state);
    var seen = arena.dupe(u8, entry.contents()) catch "";
    var run = false;
    while (entry.next()) |key| {
        if (!std.mem.eql(u8, seen, entry.contents())) {
            seen = arena.dupe(u8, entry.contents()) catch "";
            state.index = 0;
            state.follow = true;
            listed = listFor(props, state);
        }
        const count = listed.usable;
        if (count == 0) continue;
        const index = @min(state.index, count - 1);
        state.index = switch (key.code) {
            .down => (index + 1) % count,
            .up => (index + count - 1) % count,
            .enter, .kp_enter => {
                run = true;
                entry.consume();
                continue;
            },
            else => continue,
        };
        state.follow = true;
        entry.consume();
        dvui.refresh(null, @src(), wd.id);
    }
    if (!std.mem.eql(u8, seen, entry.contents())) {
        state.index = 0;
        state.follow = true;
        listed = listFor(props, state);
    }
    entry.arrange();
    entry.paint(.{ .caret = .pink });
    defer entry.deinit();
    return .{
        .listed = listed,
        .query = arena.dupe(u8, entry.contents()) catch "",
        .run = run,
        .focused = entry.focused(),
        .pressed = entry.pressed(),
        .node = wd.accesskit_node(),
    };
}

const List = struct { id: dvui.Id, active: ?dvui.Id = null, clicked: bool = false };

fn drawList(src: std.lang.SourceLocation, props: Props, listed: Order, state: *State, width: f32) List {
    const content = listed.height();
    const height = @min(content, pixels.number(@max(1, props.rows) * row_height));
    state.scroll.virtual_size = .{ .w = width, .h = content };
    if (state.follow) {
        state.follow = false;
        state.scroll.viewport.y = listed.follow(state.index, state.scroll.viewport.y, height);
    }
    const scroll = dvui.scrollArea(src, .{ .scroll_info = &state.scroll, .vertical_bar = if (Layer.decorative()) .hide else .auto_overlay, .process_events_after = !Layer.decorative() }, .{
        .role = .list_box,
        .label = .{ .text = props.label },
        .background = false,
        .min_size_content = .{ .w = 0, .h = height },
        .max_size_content = .height(height),
        .expand = .horizontal,
    });
    defer scroll.deinit();
    var result: List = .{ .id = scroll.data().id };
    // The arrows skip what cannot run, so the index counts only what can.
    const active = listed.at(state.index);
    var place: usize = 0;
    var group: ?*layout.Flex = null;
    for (listed.found, 0..) |found, i| {
        const command = props.commands[found.command];
        if (listed.titled(i)) {
            if (group) |last| last.deinit();
            group = drawGroup(@src(), command.group.?);
        } else if (listed.grouped and command.group == null) {
            if (group) |last| last.deinit();
            group = null;
        }
        const disabled = props.disabled or command.disabled;
        const row = layout.row(@src(), .{ .gap = 12, .cross = .center }, .{
            .id_extra = identity.extra(command.id),
            .role = .list_box_option,
            .label = .{ .text = command.label },
            .padding = .{ .x = padding, .w = padding },
            .expand = .horizontal,
        });
        defer row.deinit();
        const touch = pick.touch(&row.wd, disabled);
        if (touch.moved or touch.clicked) state.index = place;
        if (touch.clicked) result.clicked = true;
        if (!command.disabled) place += 1;

        const current = found.command == active;
        if (current) result.active = row.wd.id;
        access.selected(&row.wd, current);
        drawOption(&row.wd, command, found.letters, current);
    }
    if (group) |last| last.deinit();
    pick.keepFocus(scroll.data());
    return result;
}

fn drawGroup(src: std.lang.SourceLocation, name: []const u8) *layout.Flex {
    const group = layout.column(src, .{}, .{
        .id_extra = identity.extra(name),
        .role = .group,
        .label = .{ .text = name },
        .expand = .horizontal,
    });
    text.draw(@src(), name, .{ .color = theme.tone(.muted) }, .{
        .role = .none,
        .padding = .{ .x = padding, .y = 6, .w = padding, .h = 2 },
    });
    return group;
}

fn drawOption(row: *dvui.WidgetData, command: Command, letters: []const bool, current: bool) void {
    const tokens = theme.current();
    const alpha = dvui.alpha(if (command.disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);
    if (current) {
        var painter: Painter = .init(row.borderRectScale());
        painter.rect(0, 0, row.borderRect().w, row_height, tokens.paper);
        painter.finish();
    }

    // The label takes the room that the keys leave.
    var wd: dvui.WidgetData = .init(@src(), .{}, .{
        .name = "Command",
        .role = .none,
        .min_size_content = .{ .w = 0, .h = row_height },
        .expand = .horizontal,
    });
    wd.register();
    const rs = wd.contentRectScale();
    const color = if (current) tokens.ink else tokens.paper;
    const shown = text.body.fit(command.label, wd.contentRect().w);
    var painter: Painter = .init(rs);
    var x: f32 = 0;
    var runs: Runs = .{ .text = shown, .marked = letters };
    while (runs.next()) |run| {
        const width = text.body.width(run.text);
        const found = run.marked and !current;
        text.paint(rs, run.text, x, 5, .{ .color = if (found) tokens.blue else color, .dy = 1 });
        // Blue on paper is hard to read, so the current option underlines them.
        if (run.marked and current) painter.rect(x, 16, width, 1, color);
        x += width;
    }
    if (shown.len < command.label.len) text.paint(rs, text.ellipsis, x, 5, .{ .color = color, .dy = 1 });
    painter.finish();
    wd.minSizeSetAndRefresh();
    wd.minSizeReportToParent();

    if (command.keys.len > 0) binding.draw(@src(), .{
        .input = if (command.keys.len > 1) .chord else .key,
        .keys = command.keys,
        .face = command.face,
    }, .{});
}

/// Splits a label where its marked letters begin and end.
const Runs = struct {
    text: []const u8,
    /// One per character. Nothing is marked beyond the end.
    marked: []const bool,
    position: usize = 0,
    character: usize = 0,

    const Run = struct { text: []const u8, marked: bool };

    fn next(runs: *Runs) ?Run {
        if (runs.position >= runs.text.len) return null;
        const start = runs.position;
        const marked = runs.mark();
        while (runs.position < runs.text.len and runs.mark() == marked) {
            runs.position += std.unicode.utf8ByteSequenceLength(runs.text[runs.position]) catch 1;
            runs.character += 1;
        }
        return .{ .text = runs.text[start..@min(runs.position, runs.text.len)], .marked = marked };
    }

    fn mark(runs: *const Runs) bool {
        return runs.character < runs.marked.len and runs.marked[runs.character];
    }
};

const Found = struct {
    command: usize,
    score: i32 = 0,
    /// Which characters of the label matched.
    letters: []const bool = &.{},
};

/// The commands as listed.
const Order = struct {
    commands: []const Command,
    found: []const Found = &.{},
    /// Groups show their names, and keep their first position. A search ranks across them instead.
    grouped: bool = false,
    usable: usize = 0,

    /// The command at an index that counts the ones that can run.
    fn at(order: Order, index: usize) ?usize {
        if (order.usable == 0) return null;
        const place = order.position(index);
        return order.found[place].command;
    }

    fn position(order: Order, index: usize) usize {
        var left = @min(index, order.usable - 1);
        for (order.found, 0..) |found, i| {
            if (order.commands[found.command].disabled) continue;
            if (left == 0) return i;
            left -= 1;
        }
        unreachable;
    }

    /// Whether the name of a group goes above this place.
    fn titled(order: Order, place: usize) bool {
        const group = order.commands[order.found[place].command].group;
        if (!order.grouped or group == null) return false;
        return place == 0 or !sameGroup(group, order.commands[order.found[place - 1].command].group);
    }

    fn top(order: Order, place: usize) f32 {
        var y: f32 = 0;
        for (0..place) |i| y += row_height + if (order.titled(i)) @as(f32, group_height) else 0;
        return if (place < order.found.len and order.titled(place)) y + group_height else y;
    }

    fn height(order: Order) f32 {
        return order.top(order.found.len);
    }

    /// Where to scroll so that an option shows. The first one also shows the name of its group.
    fn follow(order: Order, index: usize, offset: f32, room: f32) f32 {
        if (index == 0 or order.usable == 0) return 0;
        const y = order.top(order.position(index));
        if (y < offset) return y;
        return @max(offset, y + row_height - room);
    }
};

fn sameGroup(a: ?[]const u8, b: ?[]const u8) bool {
    if (a == null or b == null) return a == null and b == null;
    return std.mem.eql(u8, a.?, b.?);
}

fn search(arena: std.mem.Allocator, commands: []const Command, query: []const u8) !Order {
    const needle = try fold(arena, std.mem.trim(u8, query, &std.ascii.whitespace));
    var found: std.ArrayList(Found) = .empty;
    if (needle.len > 0) {
        for (commands, 0..) |command, i| {
            const label = try fold(arena, command.label);
            if (try match(arena, label, needle)) |hit| {
                try found.append(arena, .{ .command = i, .score = hit.score, .letters = hit.letters });
            } else if (std.mem.findPos(u21, try fold(arena, command.keywords), 0, needle) != null) {
                try found.append(arena, .{ .command = i });
            }
        }
        // Equal scores keep their order.
        std.mem.sort(Found, found.items, {}, better);
    } else for (commands, 0..) |command, first| {
        const seen = for (commands[0..first]) |earlier| {
            if (sameGroup(earlier.group, command.group)) break true;
        } else false;
        if (seen) continue;
        for (commands[first..], first..) |member, i| {
            if (sameGroup(member.group, command.group)) try found.append(arena, .{ .command = i });
        }
    }
    var usable: usize = 0;
    for (found.items) |item| usable += @intFromBool(!commands[item.command].disabled);
    return .{ .commands = commands, .found = found.items, .grouped = needle.len == 0, .usable = usable };
}

fn better(_: void, a: Found, b: Found) bool {
    return a.score > b.score;
}

const Match = struct { score: i32, letters: []const bool };

/// The matched letters, or nothing. Whole words beat letters scattered along the label.
fn match(arena: std.mem.Allocator, label: []const u21, query: []const u21) !?Match {
    const letters = try arena.alloc(bool, label.len);
    @memset(letters, false);
    if (std.mem.find(u21, label, query)) |whole| {
        @memset(letters[whole..][0..query.len], true);
        const starts = whole == 0 or !wordy(label[whole - 1]);
        return .{ .score = @as(i32, if (starts) 300 else 200) - toInt(whole), .letters = letters };
    }
    var first: ?usize = null;
    var next: usize = 0;
    for (query) |letter| {
        if (letter == ' ') continue;
        const at = std.mem.findScalarPos(u21, label, next, letter) orelse return null;
        letters[at] = true;
        first = first orelse at;
        next = at + 1;
    }
    return .{ .score = 100 - toInt(next - 1 - first.?), .letters = letters };
}

fn toInt(place: usize) i32 {
    return @intCast(place);
}

/// Letters and digits. Nearly everything outside of ASCII is a letter.
fn wordy(character: u21) bool {
    return character >= 0xC0 or std.ascii.isAlphanumeric(@intCast(character & 0x7F)) and character < 0x80;
}

/// The characters in lower case.
fn fold(arena: std.mem.Allocator, string: []const u8) ![]const u21 {
    var characters: std.ArrayList(u21) = .empty;
    var iterator = (std.unicode.Utf8View.init(string) catch return &.{}).iterator();
    while (iterator.nextCodepoint()) |character| try characters.append(arena, lower(character));
    return characters.items;
}

test "whole words come first, then scattered letters, then keywords" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const commands = [_]Command{
        .{ .id = "scatter", .label = "TAPE OPEN RACK" },
        .{ .id = "keywords", .label = "PLAY", .keywords = "Top" },
        .{ .id = "inside", .label = "STOP" },
        .{ .id = "word", .label = "GO TOP" },
        .{ .id = "none", .label = "MUTE" },
    };
    const order = try search(arena, &commands, " top ");
    const expected = [_]usize{ 3, 2, 0, 1 };
    try std.testing.expectEqual(expected.len, order.found.len);
    for (expected, order.found) |command, found| try std.testing.expectEqual(command, found.command);
    // T..., the O of OPEN, and the P after it.
    for (order.found[2].letters, 0..) |marked, i| {
        try std.testing.expectEqual(i == 0 or i == 5 or i == 6, marked);
    }
    try std.testing.expect(order.found[3].letters.len == 0);
}

test "a search ignores the case of any letter" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const commands = [_]Command{ .{ .id = "a", .label = "ŁADUJ ŻÓŁĆ" }, .{ .id = "b", .label = "MUTE", .keywords = "ŽLUŤ" } };
    for ([_][]const u8{ "ład", "żół", "žlu" }, [_]usize{ 0, 0, 1 }) |query, command| {
        const order = try search(arena_state.allocator(), &commands, query);
        try std.testing.expectEqual(1, order.found.len);
        try std.testing.expectEqual(command, order.found[0].command);
    }
}

test "groups keep their first position, and scrolling follows the selection" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const commands = [_]Command{
        .{ .id = "a", .label = "A", .group = "ONE" },
        .{ .id = "b", .label = "B", .group = "TWO", .disabled = true },
        .{ .id = "c", .label = "C", .group = "ONE" },
        .{ .id = "d", .label = "D", .group = "TWO" },
    };
    const order = try search(arena_state.allocator(), &commands, "");
    const expected = [_]usize{ 0, 2, 1, 3 };
    for (expected, order.found) |command, found| try std.testing.expectEqual(command, found.command);
    try std.testing.expectEqual(3, order.usable);
    try std.testing.expectEqual(3, order.at(2).?);
    try std.testing.expectEqual(3, order.at(9).?);
    // Two names and four rows.
    try std.testing.expectEqual(2 * group_height + 4 * row_height, order.height());
    try std.testing.expectEqual(0, order.follow(0, 30, 44));
    try std.testing.expectEqual(order.height() - 44, order.follow(2, 0, 44));
    try std.testing.expectEqual(group_height + row_height, order.follow(1, 100, 44));
}

test "runs cover the label" {
    var runs: Runs = .{ .text = "ÀBCD", .marked = &.{ true, true, false } };
    const first = runs.next().?;
    try std.testing.expectEqualStrings("ÀB", first.text);
    try std.testing.expect(first.marked);
    try std.testing.expectEqualStrings("CD", runs.next().?.text);
    try std.testing.expectEqual(null, runs.next());
}

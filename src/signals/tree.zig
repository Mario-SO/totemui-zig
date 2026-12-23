//! Rows that nest. Branches open and close, and one row is selected.
const std = @import("std");
const dvui = @import("dvui");
const types = @import("../types.zig");
const theme = @import("../theme.zig");
const access = @import("../internal/access.zig");
const controls = @import("../internal/control.zig");
const frames = @import("../internal/frame.zig");
const layout = @import("../internal/layout.zig");
const text = @import("../internal/text.zig");
const Painter = @import("../internal/pixels.zig").Painter;

pub const Node = struct {
    id: []const u8,
    label: []const u8,
    /// Even an empty list makes this a branch.
    children: ?[]const Node = null,
    tone: types.Tone = .paper,
    /// A short reading at the end of the row.
    note: ?[]const u8 = null,
};

/// The open ids live until the end of the frame.
pub const Reading = struct {
    nodes: []const Node,
    selected: ?[]const u8,
    expanded: []const []const u8,
    disabled: bool,
};

pub const Om = struct {
    /// Dotted lines under the open branches.
    guides: bool = true,
    notes: bool = true,
};

pub const Expanded = union(enum) {
    /// The branches that are open at first. The tree keeps track of them from there.
    initially: []const []const u8,
    /// The branches that are open. Change them yourself when `result.toggled` says so.
    now: []const []const u8,
};

pub const Props = struct {
    label: []const u8,
    nodes: []const Node,
    /// The id of the selected row. The tree writes ids from `nodes` here.
    selected: *?[]const u8,
    expanded: Expanded = .{ .initially = &.{} },
    /// Null fills the width that the parent gives.
    width: ?f32 = 200,
    disabled: bool = false,
    om: Om = .{},
    regions: types.Regions(Reading) = .{},
};

pub const Toggle = struct { id: []const u8, open: bool };

pub const Result = struct {
    /// Another row was selected this frame.
    changed: bool,
    /// The branch that was opened or closed this frame.
    toggled: ?Toggle,
    reading: Reading,
};

const row_height = 17;
const padding = 4;
const indent = 12;
/// The box of a branch, or the space around the mark of a leaf.
const box = 9;
const box_gap = 6;
const note_gap = 8;

pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
    const arena = dvui.currentWindow().arena();
    var outside = frames.outside(opts);
    if (props.width == null and outside.expand == null) outside.expand = .horizontal;
    const owner = dvui.parentGet().extendId(src, opts.idExtra());
    const kept: []const u64 = switch (props.expanded) {
        .now => |ids| hashes(arena, ids),
        .initially => |ids| dvui.dataGetSlice(null, owner, "_open", []u64) orelse hashes(arena, ids),
    };
    var rows: std.ArrayList(Row) = .empty;
    collect(arena, &rows, props.nodes, kept, 0, null) catch dvui.log.err("totemui ran out of memory", .{});

    var reading: Reading = .{
        .nodes = props.nodes,
        .selected = props.selected.*,
        .expanded = opened(arena, props.nodes, kept),
        .disabled = props.disabled,
    };
    var frame: frames.Frame(Reading) = .init(src, "Tree", props.regions, reading, outside);
    defer frame.deinit();

    const before = props.selected.*;
    const toggled = drawRows(@src(), props, rows.items, .{
        .expand = outside.expand,
        .min_size_content = if (props.width) |width| .{ .w = width } else null,
        .max_size_content = if (props.width) |width| .width(width) else null,
    }, frames.inside(opts, props.label));
    var open = kept;
    if (toggled) |toggle| {
        if (props.expanded == .initially) open = switched(arena, kept, toggle);
        dvui.refresh(null, @src(), owner);
    }
    if (props.expanded == .initially) dvui.dataSetSlice(null, owner, "_open", open);

    reading.selected = props.selected.*;
    reading.expanded = opened(arena, props.nodes, open);
    frame.reading = reading;
    return .{ .changed = !same(before, props.selected.*), .toggled = toggled, .reading = reading };
}

const Row = struct {
    node: *const Node,
    depth: usize,
    /// Row of the branch that holds this one.
    parent: ?usize,
    open: bool,
    /// Among its siblings.
    position: usize,
    count: usize,
};

/// The rows that show, top to bottom.
fn collect(
    arena: std.mem.Allocator,
    rows: *std.ArrayList(Row),
    nodes: []const Node,
    open: []const u64,
    depth: usize,
    parent: ?usize,
) !void {
    for (nodes, 0..) |*node, position| {
        const index = rows.items.len;
        const shows = node.children != null and holds(open, node.id);
        try rows.append(arena, .{
            .node = node,
            .depth = depth,
            .parent = parent,
            .open = shows,
            .position = position,
            .count = nodes.len,
        });
        if (shows) try collect(arena, rows, node.children.?, open, depth + 1, index);
    }
}

// The open branches are kept as hashes, because an app may build its ids anew on every frame.

fn hash(id: []const u8) u64 {
    return std.hash.Wyhash.hash(0, id);
}

fn hashes(arena: std.mem.Allocator, ids: []const []const u8) []const u64 {
    const result = arena.alloc(u64, ids.len) catch return &.{};
    for (ids, result) |id, *to| to.* = hash(id);
    return result;
}

fn holds(open: []const u64, id: []const u8) bool {
    return std.mem.findScalar(u64, open, hash(id)) != null;
}

fn switched(arena: std.mem.Allocator, open: []const u64, toggle: Toggle) []const u64 {
    var result: std.ArrayList(u64) = .empty;
    const id = hash(toggle.id);
    result.ensureTotalCapacity(arena, open.len + 1) catch return open;
    for (open) |other| if (other != id) result.appendAssumeCapacity(other);
    if (toggle.open) result.appendAssumeCapacity(id);
    return result.items;
}

/// The ids of the open branches, whether they show or not.
fn opened(arena: std.mem.Allocator, nodes: []const Node, open: []const u64) []const []const u8 {
    var ids: std.ArrayList([]const u8) = .empty;
    gather(arena, &ids, nodes, open) catch return &.{};
    return ids.items;
}

fn gather(arena: std.mem.Allocator, ids: *std.ArrayList([]const u8), nodes: []const Node, open: []const u64) !void {
    for (nodes) |node| {
        const children = node.children orelse continue;
        if (holds(open, node.id)) try ids.append(arena, node.id);
        try gather(arena, ids, children, open);
    }
}

fn drawRows(src: std.lang.SourceLocation, props: Props, rows: []const Row, size: dvui.Options, opts: dvui.Options) ?Toggle {
    const defaults: dvui.Options = .{ .role = .tree };
    var group = size.override(defaults.override(opts));
    group.tab_index = null;
    const tree = layout.column(src, .{}, group);
    defer tree.deinit();
    if (props.disabled) if (tree.wd.accesskit_node()) |node| dvui.AccessKit.nodeSetDisabled(node);
    const alpha = dvui.alpha(if (props.disabled) controls.disabled_alpha else 1);
    defer dvui.alphaSet(alpha);

    const ids = dvui.currentWindow().arena().alloc(dvui.Id, rows.len) catch return null;
    // The row that had the keyboard last. Tab returns there.
    const home = dvui.dataGetPtrDefault(null, tree.wd.id, "_home", ?u64, null);
    const stop = tabStop(rows, home.*, props.selected.*);
    var target: ?usize = null;
    var chosen: ?usize = null;
    var toggled: ?Toggle = null;
    for (rows, ids, 0..) |row, *id, index| {
        var control: controls.Control = undefined;
        control.init(@src(), .{
            .size = .{ .w = 0, .h = row_height },
            .disabled = props.disabled,
            // Letters search, so they are not shortcuts here.
            .keys = .{ .text = true },
        }, .{
            .id_extra = @truncate(hash(row.node.id)),
            .role = .tree_item,
            .label = .{ .text = row.node.label },
            .tab_index = if (index == stop) opts.tab_index else 0,
            .expand = .horizontal,
        });
        defer control.deinit();
        id.* = control.wd.id;

        while (control.next()) |input| switch (input) {
            .release => |pointer| if (control.contains(pointer)) {
                chosen = index;
            },
            .key => |key| switch (press(rows, index, key)) {
                .none => {},
                .focus => |next| {
                    control.consume();
                    target = next;
                },
                .toggle => |toggle| {
                    control.consume();
                    toggled = toggle;
                },
                .choose => {
                    control.consume();
                    chosen = index;
                },
            },
            .text => |typed| if (search(rows, index, typed)) |next| {
                target = next;
            },
            else => {},
        };
        const selected = if (props.selected.*) |chosen_id| std.mem.eql(u8, chosen_id, row.node.id) else false;
        access.selected(&control.wd, selected);
        access.place(&control.wd, row.position, row.count, row.depth + 1);
        if (row.node.children != null) access.expanded(&control.wd, row.open);
        drawRow(&control, row, selected, props.om);
    }

    if (chosen) |index| {
        const node = rows[index].node;
        home.* = hash(node.id);
        if (!same(props.selected.*, node.id)) {
            props.selected.* = node.id;
            dvui.refresh(null, @src(), tree.wd.id);
        }
        if (node.children != null) toggled = .{ .id = node.id, .open = !rows[index].open };
    }
    if (target) |index| if (index < rows.len) {
        home.* = hash(rows[index].node.id);
        dvui.focusWidget(ids[index], null, null);
        dvui.refresh(null, @src(), tree.wd.id);
    };
    return toggled;
}

fn same(a: ?[]const u8, b: ?[]const u8) bool {
    if (a == null or b == null) return a == null and b == null;
    return std.mem.eql(u8, a.?, b.?);
}

/// Tab reaches the row that had the keyboard last, else the selected one, else the first.
fn tabStop(rows: []const Row, home: ?u64, selected: ?[]const u8) usize {
    if (home) |id| for (rows, 0..) |row, i| if (hash(row.node.id) == id) return i;
    if (selected) |id| for (rows, 0..) |row, i| if (std.mem.eql(u8, row.node.id, id)) return i;
    return 0;
}

const Action = union(enum) { none, focus: ?usize, toggle: Toggle, choose };

/// What a key does on a row.
fn press(rows: []const Row, index: usize, key: dvui.Event.Key) Action {
    if (key.mod.alt() or key.mod.control() or key.mod.command()) return .none;
    const row = rows[index];
    const branch = row.node.children != null;
    return switch (key.code) {
        .down => .{ .focus = index + 1 },
        .up => .{ .focus = if (index > 0) index - 1 else null },
        .home => .{ .focus = 0 },
        .end => .{ .focus = rows.len - 1 },
        // Open a branch, then enter it.
        .right => if (row.open)
            .{ .focus = if (row.node.children.?.len > 0) index + 1 else null }
        else if (branch)
            .{ .toggle = .{ .id = row.node.id, .open = true } }
        else
            .{ .focus = null },
        // Close a branch, or go out to the one around it.
        .left => if (row.open)
            .{ .toggle = .{ .id = row.node.id, .open = false } }
        else
            .{ .focus = row.parent },
        .enter, .kp_enter, .space => .choose,
        else => .none,
    };
}

/// The next row that starts with a letter.
fn search(rows: []const Row, index: usize, typed: []const u8) ?usize {
    // Space selects.
    if (typed.len == 0 or typed[0] == ' ') return null;
    const length = std.unicode.utf8ByteSequenceLength(typed[0]) catch return null;
    if (length > typed.len) return null;
    for (1..rows.len + 1) |step| {
        const next = (index + step) % rows.len;
        if (std.ascii.startsWithIgnoreCase(rows[next].node.label, typed[0..length])) return next;
    }
    return null;
}

fn drawRow(control: *const controls.Control, row: Row, selected: bool, om: Om) void {
    const tokens = theme.current();
    const rs = control.wd.contentRectScale();
    const width = control.wd.contentRect().w;
    const active = control.pressed();
    const node = row.node;
    const back = if (active)
        tokens.pink
    else if (selected)
        tokens.paper
    else if (control.hovered)
        tokens.panel
    else
        null;
    const color = if (active or selected) tokens.ink else theme.tone(node.tone);

    var painter: Painter = .init(rs);
    if (back) |fill| painter.rect(0, 0, width, row_height, fill);
    var x: f32 = padding;
    for (0..row.depth) |_| {
        // Under the middle of the parent's box.
        if (om.guides) {
            var y: f32 = 0;
            while (y < row_height) : (y += 2) painter.rect(x + 4, y, 1, 1, tokens.line);
        }
        x += indent;
    }
    const top = (row_height - box) / 2;
    if (node.children == null) {
        painter.rect(x + 3, top + 3, 3, 3, tokens.line);
    } else {
        painter.border(x, top, box, box, 1, if (selected) color else tokens.muted);
        painter.rect(x + 2, top + 4, 5, 1, color);
        if (!row.open) painter.rect(x + 4, top + 2, 1, 5, color);
    }
    control.drawRing(&painter, .blue);
    painter.finish();

    x += box + box_gap;
    var room = width - padding - x;
    if (om.notes) if (node.note) |note| {
        const noted = text.body.width(note);
        text.paint(rs, note, width - padding - noted, 3, .{ .color = if (selected) color else tokens.muted });
        room -= noted + note_gap;
    };
    text.paintClipped(rs, node.label, x, 3, room, .{ .color = color });
}

const sample = [_]Node{
    .{ .id = "src", .label = "SRC", .children = &.{
        .{ .id = "lib", .label = "LIB", .children = &.{.{ .id = "core", .label = "CORE" }} },
        .{ .id = "app", .label = "APP" },
    } },
    .{ .id = "docs", .label = "DOCS", .children = &.{} },
    .{ .id = "readme", .label = "README" },
};

test "open branches add rows, and toggling keeps the others" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    // LIB is open, but inside a closed branch.
    var open = hashes(arena, &.{"lib"});
    var rows: std.ArrayList(Row) = .empty;
    try collect(arena, &rows, &sample, open, 0, null);
    try std.testing.expectEqual(3, rows.items.len);

    open = switched(arena, open, .{ .id = "src", .open = true });
    rows = .empty;
    try collect(arena, &rows, &sample, open, 0, null);
    try std.testing.expectEqual(6, rows.items.len);
    const core = rows.items[2];
    try std.testing.expectEqualStrings("core", core.node.id);
    try std.testing.expectEqual(2, core.depth);
    try std.testing.expectEqual(1, core.parent.?);
    try std.testing.expectEqual(2, rows.items[3].count);
    try std.testing.expectEqual(2, opened(arena, &sample, open).len);

    open = switched(arena, open, .{ .id = "src", .open = false });
    try std.testing.expectEqual(1, open.len);
}

test "letters wrap around, and Tab stops at a row that shows" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    var rows: std.ArrayList(Row) = .empty;
    try collect(arena_state.allocator(), &rows, &sample, &.{}, 0, null);
    try std.testing.expectEqual(2, search(rows.items, 0, "r").?);
    try std.testing.expectEqual(0, search(rows.items, 2, "s").?);
    try std.testing.expectEqual(0, search(rows.items, 0, "s").?);
    try std.testing.expectEqual(null, search(rows.items, 0, "c"));
    try std.testing.expectEqual(1, tabStop(rows.items, null, "docs"));
    try std.testing.expectEqual(2, tabStop(rows.items, hash("readme"), "docs"));
    try std.testing.expectEqual(0, tabStop(rows.items, hash("core"), "core"));
}

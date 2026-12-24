//! Rows and columns with gaps, alignment and wrapping.
//!
//! `dvui.box` packs children edge to edge and `dvui.flexbox` wraps them without gaps. The
//! components were laid out with CSS flex, so this container adds what that needs: a gap on both
//! axes, alignment across the line, justification along it, and wrapping.
//!
//! Like every DVUI container it learns the size of its content while drawing it, and uses that
//! size on the next frame. It asks for that frame itself whenever a size changes.
const std = @import("std");
const dvui = @import("dvui");

const Options = dvui.Options;
const Rect = dvui.Rect;
const Size = dvui.Size;

pub const Align = enum { start, center, end, stretch };
pub const Justify = enum { start, center, end, between };

pub const Init = struct {
    dir: dvui.enums.Direction = .horizontal,
    /// Space between children along the container.
    gap: f32 = 0,
    /// Space between wrapped lines.
    line_gap: f32 = 0,
    /// Position across the line. A child's own gravity takes over when it is not zero.
    cross: Align = .start,
    justify: Justify = .start,
    /// Break lines when children run out of room. A wrapping row reports no width of its own, so
    /// give it one: `expand = .horizontal`, a `min_size_content`, or `hug`.
    /// After 64 lines the rest stays on the last one: put lists of that length in a column.
    wrap: bool = false,
    /// With `wrap`, ask for the width that everything needs on one line, up to the width of the parent.
    /// This is `fit-content` in CSS, for a group inside another wrapping row.
    hug: bool = false,
    /// The id to use instead of one from the call site and the parent, for a container that keeps its
    /// children's state while its parent changes.
    id: ?dvui.Id = null,
};

const Line = struct { main: f32 = 0, cross: f32 = 0, children: u16 = 0, growers: u16 = 0 };
/// Lines are counted in the widget itself, so that a row allocates nothing.
const max_lines = 64;

pub fn row(src: std.lang.SourceLocation, options: Init, opts: Options) *Flex {
    var horizontal = options;
    horizontal.dir = .horizontal;
    return flex(src, horizontal, opts);
}

pub fn column(src: std.lang.SourceLocation, options: Init, opts: Options) *Flex {
    var vertical = options;
    vertical.dir = .vertical;
    return flex(src, vertical, opts);
}

fn flex(src: std.lang.SourceLocation, options: Init, opts: Options) *Flex {
    const result = dvui.widgetAlloc(Flex);
    result.init(src, options, opts);
    return result;
}

pub const Flex = struct {
    wd: dvui.WidgetData,
    options: Init,
    /// Sizes of the lines on the previous frame.
    before: []const Line,
    lines: [max_lines]Line = @splat(.{}),
    line: usize = 0,
    /// Start of the current line across the container, and end of the last child along it.
    across: f32 = 0,
    along: f32 = 0,
    /// Extent of the child being drawn, and whether it had room before it.
    child: Rect = .{},
    child_gap: f32 = 0,
    child_grows: bool = false,

    pub fn init(self: *Flex, src: std.lang.SourceLocation, options: Init, opts: Options) void {
        const defaults: Options = .{ .name = "Flex" };
        self.* = .{ .wd = .init(src, .{ .id_override = options.id }, defaults.override(opts)), .options = options, .before = &.{} };
        self.before = dvui.dataGetSlice(null, self.wd.id, "_lines", []const Line) orelse &.{};
        self.wd.register();
        self.wd.borderAndBackground(.{ .fade = 0 });
        dvui.parentSet(self.widget());
    }

    pub fn widget(self: *Flex) dvui.Widget {
        return .init(self, data, rectFor, screenRectScale, minSizeForChild);
    }

    pub fn data(self: *Flex) *dvui.WidgetData {
        return self.wd.validate();
    }

    pub fn screenRectScale(self: *Flex, rect: Rect) dvui.RectScale {
        return self.wd.contentRectScale().rectToRectScale(rect);
    }

    pub fn rectFor(self: *Flex, _: dvui.Id, min: Size, expand: Options.Expand, gravity: Options.Gravity) Rect {
        const room = self.mainAxis(self.wd.contentRect().size());
        const main = self.mainAxis(min);
        const cross = self.crossAxis(min);
        const grows = if (self.options.dir == .horizontal) expand.isHorizontal() else expand.isVertical();
        self.child_gap = if (self.lines[self.line].children > 0 and (main > 0 or grows)) self.options.gap else 0;

        // Only the sizes that children ask for decide. What alignment and growing made of them in this
        // frame would keep a line broken, or whole, after the room for it has changed.
        const asked = self.lines[self.line];
        if (self.options.wrap and asked.children > 0 and
            asked.main + self.child_gap + main > room + 0.01 and self.line + 1 < max_lines)
        {
            self.breakLine();
        }

        const known = if (self.line < self.before.len) self.before[self.line] else null;
        const spare = room - if (known) |line| line.main else room;
        const slack = @max(0, spare);
        const stretches = self.options.cross == .stretch or
            if (self.options.dir == .horizontal) expand.isVertical() else expand.isHorizontal();

        var length = main;
        self.child_grows = grows;
        if (known) |line| {
            if (grows and line.growers > 0) {
                // Children that take the spare room also give it up, so a scroll area shrinks to fit.
                length = @max(0, length + spare / @as(f32, @floatFromInt(line.growers)));
            } else if (line.growers == 0) switch (self.options.justify) {
                .start => {},
                .center => if (self.along == 0) {
                    self.along = slack / 2;
                },
                .end => if (self.along == 0) {
                    self.along = slack;
                },
                .between => if (self.child_gap > 0 or self.lines[self.line].children > 0) {
                    const spaces: f32 = @floatFromInt(@max(1, line.children -| 1));
                    self.child_gap += slack / spaces;
                },
            };
        } else if (grows and !self.options.wrap) {
            length = @max(0, room - self.along - self.child_gap);
        }

        // A single line fills the container, so that alignment uses all of its room.
        const single = !self.options.wrap or self.before.len == 1;
        const breadth = if (single)
            self.crossAxis(self.wd.contentRect().size())
        else if (known) |line| line.cross else cross;
        const thickness = if (!stretches) cross else if (single and known != null) breadth else @max(cross, breadth);
        const own = if (self.options.dir == .horizontal) gravity.y else gravity.x;
        const place: f32 = if (own != 0) own else switch (self.options.cross) {
            .start, .stretch => 0,
            .center => 0.5,
            .end => 1,
        };
        const offset = self.across + @max(0, breadth - thickness) * place;
        const start = self.along + self.child_gap;
        self.child = if (self.options.dir == .horizontal)
            .{ .x = start, .y = offset, .w = length, .h = thickness }
        else
            .{ .x = offset, .y = start, .w = thickness, .h = length };
        return self.child;
    }

    pub fn minSizeForChild(self: *Flex, size: Size) void {
        const main = self.mainAxis(size);
        const line = &self.lines[self.line];
        line.cross = @max(line.cross, self.crossAxis(size));
        // An empty child takes no gap, as if it had `display: none`.
        if (main <= 0 and !self.child_grows) return;
        if (line.children > 0) line.main += self.options.gap;
        line.main += main;
        line.children += 1;
        line.growers += @intFromBool(self.child_grows);
        const extent = self.mainAxis(self.child.size());
        self.along += self.child_gap + if (self.child_grows) extent else @max(main, extent);
    }

    pub fn deinit(self: *Flex) void {
        defer if (dvui.widgetIsAllocated(self)) dvui.widgetFree(self);
        const lines = self.lines[0 .. self.line + 1];
        var main: f32 = 0;
        var cross: f32 = 0;
        for (lines, 0..) |line, i| {
            main = @max(main, line.main);
            cross += line.cross + if (i > 0) self.options.line_gap else 0;
        }
        // A wrapping row fits in any width: it asks for its height only, unless it hugs its content.
        if (self.options.wrap) main = if (self.options.hug) @min(self.unwrapped(lines), self.available()) else 0;
        const content: Size = if (self.options.dir == .horizontal)
            .{ .w = main, .h = cross }
        else
            .{ .w = cross, .h = main };

        const same = self.before.len == lines.len and
            std.mem.eql(u8, std.mem.sliceAsBytes(self.before), std.mem.sliceAsBytes(lines));
        if (!same) dvui.refresh(null, @src(), self.wd.id);
        dvui.dataSetSlice(null, self.wd.id, "_lines", @as([]const Line, lines));

        self.wd.minSizeMax(self.wd.options.padSize(content));
        self.wd.minSizeSetAndRefresh();
        self.wd.minSizeReportToParent();
        dvui.parentReset(self.wd.id, self.wd.parent);
    }

    fn breakLine(self: *Flex) void {
        const known: ?Line = if (self.line < self.before.len) self.before[self.line] else null;
        const cross = if (known) |line| line.cross else self.lines[self.line].cross;
        self.across += cross + self.options.line_gap;
        self.along = 0;
        self.child_gap = 0;
        self.line += 1;
    }

    /// The length of all children on a single line.
    fn unwrapped(self: *const Flex, lines: []const Line) f32 {
        var total: f32 = 0;
        var filled: usize = 0;
        for (lines) |line| {
            total += line.main;
            filled += @intFromBool(line.children > 0);
        }
        return total + self.options.gap * @as(f32, @floatFromInt(filled -| 1));
    }

    /// The most room that the parent can give to the content.
    fn available(self: *const Flex) f32 {
        const room = self.mainAxis(self.wd.parent.data().contentRect().size());
        return @max(0, room - self.mainAxis(self.wd.options.padSize(.{})));
    }

    fn mainAxis(self: *const Flex, size: Size) f32 {
        return if (self.options.dir == .horizontal) size.w else size.h;
    }

    fn crossAxis(self: *const Flex, size: Size) f32 {
        return if (self.options.dir == .horizontal) size.h else size.w;
    }
};

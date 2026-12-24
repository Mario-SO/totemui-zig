//! The simulation behind the traffic console: aircraft that fly their clearances, and the
//! conflicts between them.
const std = @import("std");
const totemui = @import("totemui");
const bounded = @import("bounded.zig");
const round = @import("motion.zig").round;

const Face = totemui.Face;
const Kind = totemui.readouts.blip.Kind;
const Point = totemui.Point;

/// The sector reaches this far from its middle on both axes.
const edge = 64;
const exit: Point = .{ .x = 64, .y = 40 };

pub const Target = struct {
    id: []const u8,
    x: f64,
    y: f64,
    /// Degrees, clockwise from north.
    hdg: f64,
    spd: f64,
    /// A flight level.
    alt: f64,
    cleared_alt: f64,
    cleared_hdg: f64,
    squawk: []const u8,
    kind: Kind,
    hold: bool = false,
    handed: bool = false,
    trail: bounded.Recent(Point, 14),

    fn of(id: []const u8, x: f64, y: f64, hdg: f64, spd: f64, alt: f64, squawk: []const u8, kind: Kind) Target {
        return .{
            .id = id,
            .x = x,
            .y = y,
            .hdg = hdg,
            .spd = spd,
            .alt = alt,
            .cleared_alt = alt,
            .cleared_hdg = hdg,
            .squawk = squawk,
            .kind = kind,
            .trail = .of(&.{.{ .x = x, .y = y }}),
        };
    }

    pub fn point(target: *const Target) Point {
        return .{ .x = target.x, .y = target.y };
    }

    fn fly(target: *Target, dt: f64, steer: ?Point, record: bool) void {
        const want = if (steer) |to| bearing(target.point(), to) else target.cleared_hdg;
        const turn = @mod(want - target.hdg + 540, 360) - 180;
        target.hdg = @mod(target.hdg + if (target.hold) 9 * dt else std.math.clamp(turn, -6 * dt, 6 * dt), 360);
        target.alt += std.math.clamp(target.cleared_alt - target.alt, -2 * dt, 2 * dt);
        target.cleared_hdg = want;
        const a = std.math.degreesToRadians(target.hdg);
        target.x += @sin(a) * target.spd * dt / 90;
        target.y += @cos(a) * target.spd * dt / 90;
        // Whoever leaves comes back on the other side, without a trail across the sector.
        if (@abs(target.x) > edge or @abs(target.y) > edge) {
            if (@abs(target.x) > edge) target.x = -std.math.copysign(@as(f64, edge - 1), target.x);
            if (@abs(target.y) > edge) target.y = -std.math.copysign(@as(f64, edge - 1), target.y);
            target.trail = .{};
        }
        if (record or target.trail.len == 0) target.trail.push(.{ .x = round(target.x), .y = round(target.y) });
    }
};

pub const count = 6;

/// Clockwise on the clearance wheel.
pub const Clearance = enum { CLB, DES, LFT, RGT, HOLD, DCT, HDOF, SPD };

pub const Class = enum {
    ALL,
    diamond,
    plus,
    dot,
    tick,

    pub fn includes(class: Class, kind: Kind) bool {
        return class == .ALL or std.mem.eql(u8, @tagName(class), @tagName(kind));
    }
};

pub const Message = struct { text: bounded.Line(40), highlight: Face };

/// Two targets that are too close.
pub const Conflict = struct { a: usize, b: usize };
pub const Conflicts = bounded.Recent(Conflict, count * (count - 1) / 2);

/// What the console's keys do, in their order.
pub const Key = enum { next, previous, issue, hand_off };

pub const State = struct {
    targets: [count]Target = .{
        .of("TX41", -40, 30, 110, 260, 340, "4211", .diamond),
        .of("KR07", 34, 44, 215, 230, 280, "3306", .plus),
        .of("VL22", -12, -38, 20, 180, 120, "7012", .dot),
        .of("MN63", 50, -20, 290, 250, 310, "5520", .diamond),
        .of("PQ18", -54, -10, 75, 150, 60, "1200", .tick),
        .of("ZB90", 6, 12, 160, 210, 240, "6644", .plus),
    },
    selected: usize = 0,
    cursor: Point = .{ .x = 30, .y = -12 },
    transponder: bool = true,
    /// Steer the selected target to the cursor.
    vector: bool = false,
    corridor: bool = true,
    alerts: bool = true,
    filter: Class = .ALL,
    clear: Clearance = .CLB,
    issued: u32 = 0,
    /// Seconds since the trails were last extended.
    sample: f64 = 0,
    messages: bounded.Recent(Message, 6) = .of(&.{
        .{ .text = .of("TX41 CONTACT SECTOR 12 FL340"), .highlight = .blue },
        .{ .text = .of("ZB90 MAINTAIN FL240"), .highlight = .green },
    }),

    pub fn current(state: *const State) *const Target {
        return &state.targets[state.selected];
    }

    pub fn select(state: *State, id: []const u8) void {
        for (state.targets, 0..) |target, i| if (std.mem.eql(u8, target.id, id)) {
            state.selected = i;
        };
    }

    pub fn inSector(state: *const State) usize {
        var total: usize = 0;
        for (state.targets) |target| total += @intFromBool(!target.handed);
        return total;
    }

    pub fn dimmed(state: *const State, target: *const Target) bool {
        return target.handed or !state.filter.includes(target.kind);
    }

    pub fn conflicts(state: *const State) Conflicts {
        var found: Conflicts = .{};
        for (state.targets, 0..) |a, i| for (state.targets[i + 1 ..], i + 1..) |b, j| {
            if (std.math.hypot(a.x - b.x, a.y - b.y) < 16 and @abs(a.alt - b.alt) < 40) found.push(.{ .a = i, .b = j });
        };
        return found;
    }

    pub fn advance(state: *State, dt: f64) void {
        state.sample += dt;
        const record = state.sample >= 0.5;
        if (record) state.sample = 0;
        for (&state.targets, 0..) |*target, i| {
            target.fly(dt, if (state.vector and i == state.selected) state.cursor else null, record);
        }
    }

    /// Give the selected target the clearance on the wheel.
    pub fn issue(state: *State) void {
        const target = &state.targets[state.selected];
        target.hold = false;
        switch (state.clear) {
            .CLB => target.cleared_alt = @min(400, target.cleared_alt + 40),
            .DES => target.cleared_alt = @max(20, target.cleared_alt - 40),
            .LFT => target.cleared_hdg = @mod(target.cleared_hdg + 330, 360),
            .RGT => target.cleared_hdg = @mod(target.cleared_hdg + 30, 360),
            .HOLD => target.hold = true,
            .DCT => target.cleared_hdg = bearing(target.point(), exit),
            .HDOF => target.handed = true,
            .SPD => target.spd = @max(140, target.spd - 20),
        }
        state.issued += 1;
        const Text = bounded.Line(40);
        state.messages.push(.{
            .text = switch (state.clear) {
                .CLB, .DES => Text.print("{s} {t} FL{d}", .{ target.id, state.clear, target.cleared_alt }),
                .LFT, .RGT => Text.print("{s} {t} HDG {s}", .{ target.id, state.clear, &three(target.cleared_hdg) }),
                .SPD => Text.print("{s} {t} {d} KT", .{ target.id, state.clear, target.spd }),
                .HDOF => Text.print("{s} {t} SECTOR 13", .{ target.id, state.clear }),
                .HOLD, .DCT => Text.print("{s} {t}", .{ target.id, state.clear }),
            },
            .highlight = if (state.clear == .HDOF) .pink else .green,
        });
    }

    pub fn press(state: *State, key: Key) void {
        switch (key) {
            .next => state.selected = (state.selected + 1) % count,
            .previous => state.selected = (state.selected + count - 1) % count,
            .issue => state.issue(),
            .hand_off => {
                state.clear = .HDOF;
                state.issue();
            },
        }
    }
};

/// Whether a target is one of a pair in conflict.
pub fn involved(conflicts: *const Conflicts, index: usize) bool {
    for (conflicts.items()) |pair| if (pair.a == index or pair.b == index) return true;
    return false;
}

pub fn bearing(from: Point, to: Point) f64 {
    return @mod(std.math.radiansToDegrees(std.math.atan2(to.x - from.x, to.y - from.y)) + 360, 360);
}

/// A bearing as three digits.
pub fn three(degrees: f64) [3]u8 {
    const whole: u16 = @trunc(@mod(round(degrees), 360));
    return .{ digit(whole / 100), digit(whole / 10 % 10), digit(whole % 10) };
}

fn digit(value: u16) u8 {
    return '0' + @as(u8, @intCast(value));
}

test "bearings run clockwise from north" {
    try std.testing.expectApproxEqAbs(90, bearing(.{ .x = 0, .y = 0 }, .{ .x = 5, .y = 0 }), 1e-9);
    try std.testing.expectApproxEqAbs(270, bearing(.{ .x = 0, .y = 0 }, .{ .x = -5, .y = 0 }), 1e-9);
    try std.testing.expectEqualStrings("007", &three(7.4));
    try std.testing.expectEqualStrings("000", &three(359.6));
}

test "a target turns and climbs to its clearance" {
    var state: State = .{};
    state.targets[0].cleared_hdg = 100;
    state.targets[0].cleared_alt = 380;
    state.advance(1);
    try std.testing.expectApproxEqAbs(104, state.current().hdg, 1e-9);
    try std.testing.expectApproxEqAbs(342, state.current().alt, 1e-9);
    try std.testing.expectEqual(2, state.current().trail.len);
    for (0..30) |_| state.advance(1);
    try std.testing.expectApproxEqAbs(100, state.current().hdg, 1e-9);
    try std.testing.expectEqual(380, state.current().alt);
    try std.testing.expect(state.current().trail.len <= 14);
}

test "a target that leaves the sector comes back on the other side" {
    var state: State = .{};
    state.targets[0].x = 63.9;
    state.targets[0].hdg = 90;
    state.targets[0].cleared_hdg = 90;
    state.advance(0.1);
    try std.testing.expectEqual(-63, state.current().x);
    try std.testing.expectEqual(1, state.current().trail.len);
}

test "the cursor steers the selected target while vectoring" {
    var state: State = .{ .vector = true };
    state.advance(0.1);
    try std.testing.expectApproxEqAbs(120.96, state.targets[0].cleared_hdg, 0.01);
    try std.testing.expectEqual(215, state.targets[1].cleared_hdg);
}

test "close targets at the same level are in conflict" {
    var state: State = .{};
    try std.testing.expectEqual(0, state.conflicts().len);
    state.targets[1].x = -36;
    state.targets[1].y = 30;
    try std.testing.expectEqual(0, state.conflicts().len);
    state.targets[1].alt = 301;
    const found = state.conflicts();
    try std.testing.expectEqual(1, found.len);
    try std.testing.expect(involved(&found, 0) and involved(&found, 1) and !involved(&found, 2));
}

test "clearances change the target and go out as messages" {
    const cases = [_]struct { Clearance, []const u8 }{
        .{ .CLB, "TX41 CLB FL380" },       .{ .DES, "TX41 DES FL340" },  .{ .LFT, "TX41 LFT HDG 080" },
        .{ .RGT, "TX41 RGT HDG 110" },     .{ .HOLD, "TX41 HOLD" },      .{ .DCT, "TX41 DCT" },
        .{ .HDOF, "TX41 HDOF SECTOR 13" }, .{ .SPD, "TX41 SPD 240 KT" },
    };
    var state: State = .{};
    for (cases) |case| {
        state.clear = case[0];
        state.issue();
        try std.testing.expectEqualStrings(case[1], state.messages.last().?.text.text());
        try std.testing.expectEqual(case[0] == .HOLD, state.current().hold);
    }
    try std.testing.expectEqual(cases.len, state.issued);
    try std.testing.expectEqual(6, state.messages.len);
    try std.testing.expectEqual(5, state.inSector());
    try std.testing.expect(state.dimmed(state.current()));
}

test "keys walk the targets around, and hand off" {
    var state: State = .{};
    state.press(.previous);
    try std.testing.expectEqual(5, state.selected);
    state.press(.next);
    state.press(.hand_off);
    try std.testing.expectEqual(.HDOF, state.clear);
    try std.testing.expect(state.targets[0].handed);
    state.filter = .plus;
    try std.testing.expect(!state.dimmed(&state.targets[1]) and state.dimmed(&state.targets[2]));
}

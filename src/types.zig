//! The vocabulary shared by every component.
const std = @import("std");

pub const Face = enum {
    blue,
    green,
    red,
    pink,

    pub fn tone(face: Face) Tone {
        return switch (face) {
            inline else => |tag| @field(Tone, @tagName(tag)),
        };
    }
};

pub const Tone = enum { paper, muted, blue, green, red, pink };
pub const Orientation = enum { horizontal, vertical };

/// How a value spreads along its travel. A log curve gives each octave equal room and needs
/// `min` above zero.
pub const Curve = enum { linear, log };

pub const Interval = struct { start: f64, end: f64 };
pub const Point = struct { x: f64, y: f64 };
/// A place on Earth in degrees, with north and east positive.
pub const LatLon = struct { lat: f64, lon: f64 };
pub const AxisRange = struct { min: f64, max: f64, step: f64 = 1 };

/// What made a settled edit.
pub const Source = enum { pointer, keyboard, wheel, text };

/// A settled edit: one gesture, one commit.
pub fn Commit(comptime T: type) type {
    return struct { value: T, source: Source };
}

/// What a control reports each frame.
pub fn Result(comptime Reading: type, comptime T: type) type {
    return struct {
        /// The value moved this frame, perhaps in the middle of a drag.
        changed: bool = false,
        /// A gesture settled this frame on a value other than the one it began with.
        commit: ?Commit(T) = null,
        reading: Reading,
    };
}

/// A draw function that receives the component's live reading.
///
///     .custom = .plain(drawNote)          // fn (Reading) void
///     .custom = .init(&state, State.draw) // fn (*State, Reading) void
pub fn Region(comptime Reading: type) type {
    return struct {
        context: ?*anyopaque,
        function: *const fn (context: ?*anyopaque, reading: Reading) void,

        const Self = @This();

        pub fn plain(comptime function: fn (Reading) void) Self {
            const erased = struct {
                fn call(_: ?*anyopaque, reading: Reading) void {
                    function(reading);
                }
            };
            return .{ .context = null, .function = erased.call };
        }

        /// `context` is a mutable pointer, or a const pointer that `function` takes as const.
        pub fn init(context: anytype, comptime function: fn (@TypeOf(context), Reading) void) Self {
            const Context = @TypeOf(context);
            const erased = struct {
                fn call(pointer: ?*anyopaque, reading: Reading) void {
                    function(@ptrCast(@alignCast(pointer.?)), reading);
                }
            };
            if (@typeInfo(Context) != .pointer) @compileError("a region's context must be a pointer");
            return .{ .context = @ptrCast(@constCast(context)), .function = erased.call };
        }

        pub fn draw(region: Self, reading: Reading) void {
            region.function(region.context, reading);
        }
    };
}

/// Space around a component. Every component has these four.
pub fn Regions(comptime Reading: type) type {
    return struct {
        above: ?Region(Reading) = null,
        leading: ?Region(Reading) = null,
        trailing: ?Region(Reading) = null,
        below: ?Region(Reading) = null,

        pub fn any(regions: @This()) bool {
            return regions.above != null or regions.leading != null or
                regions.trailing != null or regions.below != null;
        }
    };
}

/// One optional part of a component: hidden, the standard readout, a configured readout, or your
/// own drawing. `.on` exists only when the parent already supplies everything `Props` requires.
pub fn Part(comptime Reading: type, comptime Props: type) type {
    return if (allDefaults(Props)) union(enum) {
        off,
        on,
        with: Props,
        custom: Region(Reading),

        pub const Configured = Props;
    } else union(enum) {
        off,
        with: Props,
        custom: Region(Reading),

        pub const Configured = Props;
    };
}

/// A part that is plain text by default.
pub fn Caption(comptime Reading: type, comptime LabelProps: type) type {
    return union(enum) {
        off,
        text: []const u8,
        with: LabelProps,
        custom: Region(Reading),
    };
}

/// A part that shows a number.
pub fn Figure(comptime Reading: type) type {
    return union(enum) { off, value: f64, custom: Region(Reading) };
}

/// `Props` without the fields that a parent component supplies itself.
pub fn Owned(comptime Props: type, comptime names: []const []const u8) type {
    comptime {
        const info = @typeInfo(Props).@"struct";
        const count = info.field_names.len - names.len;
        var field_names: [count][]const u8 = undefined;
        var field_types: [count]type = undefined;
        var attributes: [count]std.lang.Type.Struct.FieldAttributes = undefined;
        var next = 0;
        for (info.field_names, info.field_types, info.field_attrs) |name, Field, attribute| {
            if (contains(names, name)) continue;
            field_names[next] = name;
            field_types[next] = Field;
            attributes[next] = attribute;
            next += 1;
        }
        const final_names = field_names;
        const final_types = field_types;
        const final_attributes = attributes;
        return @Struct(.auto, null, &final_names, &final_types, &final_attributes);
    }
}

/// Put back the fields that `Owned` removed.
pub fn complete(comptime Props: type, partial: anytype, owned: anytype) Props {
    var props: Props = undefined;
    inline for (@typeInfo(Props).@"struct".field_names) |name| {
        @field(props, name) = if (@hasField(@TypeOf(owned), name)) @field(owned, name) else @field(partial, name);
    }
    return props;
}

fn contains(names: []const []const u8, name: []const u8) bool {
    for (names) |candidate| if (std.mem.eql(u8, candidate, name)) return true;
    return false;
}

fn allDefaults(comptime Props: type) bool {
    if (@typeInfo(Props) != .@"struct") return false;
    for (@typeInfo(Props).@"struct".field_attrs) |attribute| {
        if (attribute.default_value_ptr == null) return false;
    }
    return true;
}

test "an owned field leaves the props and comes back" {
    const Props = struct { value: f64, unit: []const u8 = "%", plain: bool = false };
    const Partial = Owned(Props, &.{"value"});
    try std.testing.expect(!@hasField(Partial, "value"));

    const props = complete(Props, Partial{ .plain = true }, .{ .value = 7 });
    try std.testing.expectEqual(7, props.value);
    try std.testing.expectEqualStrings("%", props.unit);
    try std.testing.expect(props.plain);
}

test "a part has a shorthand only when nothing is required" {
    const Reading = struct {};
    try std.testing.expect(@hasField(Part(Reading, struct { a: u8 = 0 }), "on"));
    try std.testing.expect(!@hasField(Part(Reading, struct { a: u8 }), "on"));
}

test "a region carries its context" {
    const Reading = struct { value: u8 };
    const Sum = struct {
        total: u32 = 0,
        fn add(sum: *@This(), reading: Reading) void {
            sum.total += reading.value;
        }
    };
    var sum: Sum = .{};
    const region: Region(Reading) = .init(&sum, Sum.add);
    region.draw(.{ .value = 3 });
    region.draw(.{ .value = 4 });
    try std.testing.expectEqual(7, sum.total);
}

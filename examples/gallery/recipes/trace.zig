//! What became of a message: when it was sent, when it was applied and what came out.
const std = @import("std");
const totemui = @import("totemui");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const Event = totemui.readouts.event_lanes.Event;

pub const Props = struct {
    /// Milliseconds since the Unix epoch.
    sent_at: i64,
    instruction: []const u8,
    /// Seconds since the message was sent, like every time below. The cursor can move on without
    /// an acknowledgement.
    cursor: f64,
    applied: ?f64 = null,
    excerpt: []const u8 = "",
    window: totemui.Interval = .{ .start = -2, .end = 15.3 },
};

const width = 174;

pub fn draw(src: std.lang.SourceLocation, props: Props) void {
    const stack = layout.column(src, .{ .gap = 2 }, .{
        .min_size_content = .width(width),
        .max_size_content = .width(width),
    });
    defer stack.deinit();
    const applied = props.applied != null;
    {
        const row = layout.row(@src(), .{ .gap = 6 }, .{});
        defer row.deinit();
        totemui.label(@src(), .{
            .text = if (applied) "APPLIED" else "PENDING",
            .tone = if (applied) .blue else .paper,
        }, .{ .margin = .{ .w = 6 }, .tag = "trace-state" });
        totemui.label(@src(), .{ .text = "SENT", .tone = .muted }, .{});
        totemui.time(@src(), .{ .value = .{ .clock = props.sent_at } }, .{});
    }
    const events = [_]Event{
        .{ .time = 0, .shape = .dot, .tone = .paper },
        .{ .time = props.applied orelse 0, .shape = .chevron },
    };
    totemui.eventLanes(@src(), .{
        .tracks = &.{.{ .id = "message", .label = "Message", .events = events[0..if (applied) 2 else 1] }},
        .window = props.window,
        .om = .{
            .labels = false,
            .playhead = .{ .with = .{ .at = props.cursor, .om = .{ .now = false } } },
        },
    }, .{});
    const row = layout.row(@src(), .{ .gap = 6 }, .{ .expand = .horizontal });
    defer row.deinit();
    totemui.label(@src(), .{ .text = if (applied) "OUT" else "IN", .tone = .muted }, .{});
    totemui.kit.text.wrapped(@src(), if (applied) props.excerpt else props.instruction, .{
        .color = totemui.theme.tone(.paper),
    }, .{ .tag = "trace-text" });
}

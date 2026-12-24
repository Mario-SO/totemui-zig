//! Watch services, read their history and act on one that misbehaves.
const std = @import("std");
const totemui = @import("totemui");
const kit = @import("kit.zig");

const dvui = totemui.dvui;
const layout = totemui.kit.layout;
const Command = totemui.signals.command_menu.Command;
const Node = totemui.signals.tree.Node;
const text = totemui.kit.text;
const theme = totemui.theme;

const Service = enum {
    gateway,
    cdn,
    api,
    auth,
    jobs,
    postgres,
    cache,

    fn name(service: Service) []const u8 {
        return switch (service) {
            .gateway => "GATEWAY",
            .cdn => "CDN",
            .api => "API",
            .auth => "AUTH",
            .jobs => "JOBS",
            .postgres => "POSTGRES",
            .cache => "CACHE",
        };
    }

    fn named(id: []const u8) ?Service {
        for (std.enums.values(Service)) |service| if (std.mem.eql(u8, service.name(), id)) return service;
        return null;
    }
};

const Group = struct { name: []const u8, services: []const Service };
const groups = [_]Group{
    .{ .name = "EDGE", .services = &.{ .gateway, .cdn } },
    .{ .name = "CORE", .services = &.{ .api, .auth, .jobs } },
    .{ .name = "DATA", .services = &.{ .postgres, .cache } },
};
const group_names = [groups.len][]const u8{ groups[0].name, groups[1].name, groups[2].name };

// The simulation. Replace it with your own metrics.

/// Seconds of history.
const points = 60;
/// Seconds that a restart takes.
const restart_time = 5;

const Feed = struct {
    /// Percent.
    load: [points]f64,
    /// Milliseconds, for the slowest one percent.
    latency: [points]f64,
    /// Seconds until it is back, after a restart.
    down: u8 = 0,

    fn open(service: Service) Feed {
        var feed: Feed = .{ .load = undefined, .latency = undefined };
        for (&feed.load, &feed.latency, 0..) |*load, *latency, time| {
            load.* = sample(service, time);
            latency.* = latencyAt(load.*);
        }
        return feed;
    }

    /// Add a second. Returns whether the service came back in it.
    fn advance(feed: *Feed, service: Service, time: usize) bool {
        const up = feed.down == 0;
        const load = if (up) sample(service, time) else 0;
        push(&feed.load, load);
        push(&feed.latency, if (up) latencyAt(load) else 0);
        feed.down -|= 1;
        return !up and feed.down == 0;
    }

    fn push(samples: *[points]f64, value: f64) void {
        @memmove(samples[0 .. points - 1], samples[1..]);
        samples[points - 1] = value;
    }

    fn latest(feed: *const Feed) f64 {
        return feed.load[points - 1];
    }
};

fn latencyAt(load: f64) f64 {
    return 20 + load * 2.2;
}

/// Repeatable noise from 0 to 1.
fn noise(seed: f64) f64 {
    const n = @sin(seed * 127.1) * 43758.5453;
    return n - @floor(n);
}

fn sample(service: Service, time: usize) f64 {
    const index: f64 = @floatFromInt(@backingInt(service));
    const t: f64 = @floatFromInt(time);
    const load = 34 + index * 5 + 16 * @sin(t / 9 + index) + 10 * noise(t + index * 100);
    // JOBS spikes every so often.
    const spike: f64 = if (service == .jobs and time % 90 > 66) 34 else 0;
    return @min(99, load + spike);
}

const days = [_][]const u8{ "MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN" };
const hours: [24][]const u8 = hours: {
    var names: [24][]const u8 = undefined;
    for (&names, 0..) |*name, hour| name.* = std.fmt.comptimePrint("{d:0>2}", .{hour});
    break :hours names;
};
const requests: [days.len][hours.len]f64 = requests: {
    @setEvalBranchQuota(10_000);
    var rows: [days.len][hours.len]f64 = undefined;
    for (&rows, 0..) |*row, day| for (row, 0..) |*count, hour| {
        const busiest: f64 = if (day > 4) 45 else 88;
        const wave = busiest * @sin((@as(f64, hour) - 5) / 6.2);
        count.* = @round(@max(2, wave + 18 * noise(day * hours.len + hour)));
    };
    break :requests rows;
};

const Edge = struct {
    id: []const u8,
    city: []const u8,
    /// The city as the table prints it.
    title: []const u8,
    place: totemui.LatLon,
    region: []const u8,
    /// Milliseconds from `home`.
    latency: u16,
};

/// Where requests come in.
const edges = [_]Edge{
    .{ .id = "SFO", .city = "San Francisco", .title = "SAN FRANCISCO", .place = .{ .lat = 37.8, .lon = -122.4 }, .region = "USA", .latency = 138 },
    .{ .id = "GRU", .city = "São Paulo", .title = "SÃO PAULO", .place = .{ .lat = -23.5, .lon = -46.6 }, .region = "BRA", .latency = 184 },
    .{ .id = "FRA", .city = "Frankfurt", .title = "FRANKFURT", .place = .{ .lat = 50.1, .lon = 8.7 }, .region = "DEU", .latency = 24 },
    .{ .id = "BOM", .city = "Mumbai", .title = "MUMBAI", .place = .{ .lat = 19.1, .lon = 72.9 }, .region = "IND", .latency = 126 },
    .{ .id = "NRT", .city = "Tokyo", .title = "TOKYO", .place = .{ .lat = 35.8, .lon = 140.4 }, .region = "JPN", .latency = 211 },
};
const home: totemui.readouts.globe.Blip = .{
    .id = "DUB",
    .tag = "DUB",
    .label = "Dublin",
    .place = .{ .lat = 53.3, .lon = -6.3 },
    .tone = .pink,
};

// The screen.

const View = enum { overview, map, hosts, rules };
const Health = enum { ok, hot, down };

pub const State = struct {
    feeds: std.EnumArray(Service, Feed) = feeds: {
        @setEvalBranchQuota(20_000);
        var all: std.EnumArray(Service, Feed) = .initUndefined();
        for (std.enums.values(Service)) |service| all.set(service, .open(service));
        break :feeds all;
    },
    time: usize = points,
    /// The part of a second that has passed since the last sample.
    waited: f64 = 0,
    clock: totemui.Clock = .init(.fps15),
    live: bool = true,
    selected: Service = .api,
    view: View = .overview,
    /// The country of the edge that is picked.
    region: []const u8 = "BRA",
    /// Both charts read at the same place.
    cursor: ?usize = null,
    rule: Rule = .{},
    /// An alert that was dismissed.
    quiet: ?Service = null,
    asking: bool = false,
    palette: bool = false,
    journal: kit.Journal = journal: {
        @setEvalBranchQuota(20_000);
        var journal: kit.Journal = .{};
        journal.write(.{ .time = "13:02:10", .source = "DEPLOY", .level = .good }, "API 4.12.0 ROLLED OUT", .{});
        journal.write(.{ .time = "13:03:44", .source = "CACHE", .level = .warn }, "EVICTIONS ABOVE NORMAL", .{});
        break :journal journal;
    },

    const Rule = struct { limit: f64 = 85, minutes: f64 = 5, channel: []const u8 = "page", enabled: bool = true };

    fn health(state: *const State, service: Service) Health {
        const feed = state.feeds.getPtrConst(service);
        if (feed.down > 0) return .down;
        return if (feed.latest() > state.rule.limit) .hot else .ok;
    }

    /// The first service over the limit, unless its alert was dismissed.
    fn alarm(state: *const State) ?Service {
        for (std.enums.values(Service)) |service| {
            if (state.health(service) == .hot and service != state.quiet) return service;
        }
        return null;
    }

    fn advance(state: *State, seconds: f64, now: []const u8) void {
        state.waited += seconds;
        // Allow for rounding, or fifteen frames would not make a second.
        while (state.waited > 1 - 1e-6) : (state.waited -= 1) {
            for (std.enums.values(Service)) |service| {
                const back = state.feeds.getPtr(service).advance(service, state.time);
                if (back) state.journal.write(.{ .time = now, .source = service.name(), .level = .good }, "BACK UP", .{});
            }
            state.time += 1;
        }
    }

    fn restart(state: *State, now: []const u8) void {
        state.feeds.getPtr(state.selected).down = restart_time;
        state.journal.write(.{ .time = now, .source = state.selected.name(), .level = .warn }, "RESTARTING", .{});
    }

    fn save(state: *State, now: []const u8) void {
        const rule = state.rule;
        const word = if (rule.enabled) "ON" else "OFF";
        state.journal.write(.{ .time = now, .source = "RULES", .level = .good }, "LOAD ABOVE {d}% FOR {d} MIN {s}", .{
            rule.limit, rule.minutes, word,
        });
    }

    /// Do what a command of the palette says.
    fn run(state: *State, id: []const u8) void {
        state.palette = false;
        if (std.mem.eql(u8, id, "restart")) {
            state.asking = true;
        } else if (std.mem.eql(u8, id, "live")) {
            state.live = !state.live;
        } else if (std.meta.stringToEnum(View, id)) |view| {
            state.view = view;
        } else if (Service.named(id)) |service| {
            state.selected = service;
        }
    }
};

pub fn draw(state: *State) void {
    if (state.live) state.advance(kit.seconds(&state.clock), timeOfDay());

    const page = layout.column(@src(), .{}, .{
        .expand = .horizontal,
        .role = .group,
        .label = .{ .text = "Service monitor" },
    });
    defer page.deinit();
    drawHeader(state);
    if (state.alarm()) |service| drawAlarm(state, service);

    const room = kit.room();
    const beside = room >= kit.wide;
    const widths = if (beside) kit.share(2, room, .{ 210, null }) else .{ room, room };
    {
        const cells = kit.cells(@src(), beside);
        defer cells.deinit();
        drawServices(state, widths[0]);
        drawService(state, widths[1]);
    }
    {
        const cell = layout.column(@src(), .{}, .{ .margin = .{ .y = kit.gap } });
        defer cell.deinit();
        const panel = kit.panel(@src(), "EVENTS", room);
        defer panel.deinit();
        totemui.log(@src(), .{
            .label = "Events",
            .entries = state.journal.entries(dvui.currentWindow().arena()),
            .lines = 5,
            .width = kit.full,
        }, .{ .expand = .horizontal });
    }
    drawConfirmation(state);
    drawPalette(state);
    // Last, so that text fields keep their letters.
    if (totemui.shortcut("Mod+K", .{})) state.palette = true;
    if (totemui.shortcut("P", .{})) state.live = !state.live;
}

fn drawHeader(state: *State) void {
    const bar = kit.bar(@src(), .{ .margin = .{ .h = 8 } });
    defer bar.deinit();
    {
        const row = kit.row(@src(), .{});
        defer row.deinit();
        totemui.value(@src(), .{ .value = .{ .text = "PROD / EU-WEST" } }, .{});
        totemui.live(@src(), .{ .state = if (state.live) .live else .held }, .{});
    }
    {
        const row = kit.row(@src(), .{});
        defer row.deinit();
        const toggle = totemui.button(@src(), .{ .action = if (state.live) "PAUSE" else "RESUME" }, .{});
        if (toggle.clicked != null) state.live = !state.live;
        const commands = totemui.button(@src(), .{
            .action = "COMMANDS",
            .om = .{ .binding = .{ .with = .{ .input = .chord, .keys = &.{ "⌘", "K" } } } },
        }, .{});
        if (commands.clicked != null) state.palette = true;
    }
}

fn drawAlarm(state: *State, service: Service) void {
    const alert = totemui.alert(@src(), .{
        .title = kit.print("{s} ABOVE {d}%", .{ service.name(), state.rule.limit }),
        .level = .@"error",
        .content = .{ .text = "Load has crossed the limit you set." },
        .action = .init(state, drawAlarmAction),
        .dismissible = true,
        .width = kit.full,
    }, .{ .expand = .horizontal, .margin = .{ .h = 4 }, .tag = "monitor alarm" });
    if (alert.dismissed != null) state.quiet = service;
}

fn drawAlarmAction(state: *State, _: totemui.readouts.alert.Reading) void {
    if (totemui.button(@src(), .{ .action = "OPEN" }, .{}).clicked == null) return;
    state.selected = state.alarm() orelse return;
    state.view = .overview;
}

fn drawServices(state: *State, width: f32) void {
    const panel = kit.panel(@src(), "SERVICES", width);
    defer panel.deinit();
    var branches: [groups.len]Node = undefined;
    var leaves: std.EnumArray(Service, Node) = .initUndefined();
    // The leaves of a branch are neighbors, because the enum lists them in the same order.
    for (&branches, groups) |*branch, group| {
        for (group.services) |service| {
            const health = state.health(service);
            leaves.set(service, .{
                .id = service.name(),
                .label = service.name(),
                .tone = if (health == .ok) .paper else .red,
                .note = if (health == .down) "DOWN" else kit.print("{d:.0}%", .{state.feeds.getPtrConst(service).latest()}),
            });
        }
        const first = @backingInt(group.services[0]);
        branch.* = .{ .id = group.name, .label = group.name, .children = leaves.values[first..][0..group.services.len] };
    }
    var selected: ?[]const u8 = state.selected.name();
    const tree = totemui.tree(@src(), .{
        .label = "Services",
        .nodes = &branches,
        .selected = &selected,
        .expanded = .{ .initially = &group_names },
        .width = null,
    }, .{ .tag = "monitor services" });
    // A group is not a service.
    if (tree.changed) state.selected = Service.named(selected.?) orelse state.selected;
}

fn drawService(state: *State, width: f32) void {
    const panel = kit.panel(@src(), state.selected.name(), width);
    defer panel.deinit();
    {
        const bar = kit.bar(@src(), .{});
        defer bar.deinit();
        const health = state.health(state.selected);
        {
            const row = kit.row(@src(), .{});
            defer row.deinit();
            totemui.stateLamp(@src(), .{
                .state = switch (health) {
                    .ok => .on,
                    .hot => .pending,
                    .down => .off,
                },
                .om = .{ .word = false },
            }, .{});
            totemui.label(@src(), .{
                .text = switch (health) {
                    .ok => "HEALTHY",
                    .hot => "OVER LIMIT",
                    .down => "RESTARTING",
                },
                .tone = if (health == .ok) .green else .red,
            }, .{});
        }
        const restart = totemui.button(@src(), .{
            .action = "RESTART",
            .disabled = health == .down,
        }, .{ .tag = "monitor restart" });
        if (restart.clicked != null) state.asking = true;
    }

    var view: []const u8 = @tagName(state.view);
    const tabs = totemui.tabs(@src(), .{ .label = "Service views", .value = &view, .tabs = &.{
        .{ .id = "overview", .label = "OVERVIEW" },
        .{ .id = "map", .label = "MAP" },
        .{ .id = "hosts", .label = "HOSTS", .count = hosts.len },
        .{ .id = "rules", .label = "RULES" },
    } }, .{ .expand = .horizontal });
    defer tabs.deinit();
    if (tabs.changed) state.view = std.meta.stringToEnum(View, view).?;
    const stack = layout.column(@src(), .{ .gap = 8 }, .{ .expand = .horizontal, .id_extra = @backingInt(state.view) });
    defer stack.deinit();
    switch (state.view) {
        .overview => drawOverview(state),
        .map => drawMap(state),
        .hosts => drawHosts(state),
        .rules => drawRules(state),
    }
}

fn drawOverview(state: *State) void {
    const feed = state.feeds.getPtrConst(state.selected);
    const room = kit.room();
    const width = @max(160, @min(900, room) - 60);
    const range: totemui.Interval = .{ .start = -points, .end = 0 };
    totemui.chart(@src(), .{
        .label = "Load",
        .series = &.{.{ .id = "load", .label = "LOAD %", .samples = &feed.load }},
        .plot = .filled,
        .width = width,
        .height = 90,
        .range = range,
        .cursor = .{ .live = &state.cursor },
        .format = kit.whole,
        .om = .{ .scale = .{ .with = .{ .ticks = &.{ 0, 50, 100 } } }, .threshold = state.rule.limit },
    }, .{ .tag = "monitor load" });

    var median: [points]f64 = undefined;
    for (&median, feed.latency) |*half, latency| half.* = latency * 0.5;
    totemui.chart(@src(), .{
        .label = "Latency",
        .series = &.{
            .{ .id = "p50", .label = "P50 MS", .samples = &median, .tone = .green },
            .{ .id = "p99", .label = "P99 MS", .samples = &feed.latency, .tone = .pink },
        },
        .width = width,
        .height = 90,
        .max = 300,
        .range = range,
        .cursor = .{ .live = &state.cursor },
        .format = kit.whole,
        .om = .{
            .scale = .{ .with = .{ .ticks = &.{ 0, 150, 300 } } },
            .axis = .{ .with = .{ .ticks = &.{ -60, -30, 0 } } },
        },
    }, .{});

    totemui.label(@src(), .{ .text = "REQUESTS BY HOUR", .tone = .muted }, .{});
    const area = kit.sideways(@src());
    defer area.deinit();
    var rows: [days.len]totemui.readouts.heatmap.Row = undefined;
    for (&rows, days, &requests) |*row, day, *counts| row.* = .{ .id = day, .label = day, .values = counts };
    totemui.heatmap(@src(), .{
        .label = "Requests by hour",
        .rows = &rows,
        .columns = &hours,
        .tone = .green,
        .cell = std.math.clamp(@floor((room - 40) / hours.len), 8, 20),
        .om = .{ .columns = 4, .key = true },
    }, .{});
}

/// Where the edges are, and how far away.
fn drawMap(state: *State) void {
    const width = @max(160, @min(900, kit.room()) - 60);
    const row = layout.row(@src(), .{ .gap = 32, .line_gap = 32, .cross = .center, .wrap = true }, .{ .expand = .horizontal });
    defer row.deinit();

    var blips: [edges.len + 1]totemui.readouts.globe.Blip = undefined;
    var routes: [edges.len]totemui.readouts.globe.Route = undefined;
    var regions: [edges.len][]const u8 = undefined;
    blips[0] = home;
    for (blips[1..], &routes, &regions, edges) |*blip, *route, *region, edge| {
        blip.* = .{ .id = edge.id, .tag = edge.id, .label = edge.city, .place = edge.place };
        route.* = .{ .from = .{ .blip = home.id }, .to = .{ .blip = edge.id } };
        region.* = edge.region;
    }
    // The globe and the table share a region.
    var region: ?[]const u8 = state.region;
    totemui.globe(@src(), .{
        .label = "Edge locations",
        .size = std.math.clamp(width - 40, 160, 400),
        .height = 270,
        .drag = true,
        .region_selection = &region,
        .countries = &regions,
        .blips = &blips,
        .routes = &routes,
        .om = .{ .dial = true, .pin = false },
    }, .{ .tag = "monitor map" });
    if (region) |id| state.region = id;

    var cells: [edges.len][3]totemui.readouts.table.Cell = undefined;
    var rows: [edges.len]totemui.readouts.table.Row = undefined;
    for (&rows, &cells, edges) |*line, *cell, edge| {
        cell.* = .{ .{ .text = edge.id }, .{ .text = edge.title }, .{ .text = kit.print("{d}", .{edge.latency}) } };
        line.* = .{ .id = edge.region, .cells = cell };
    }
    _ = totemui.table(@src(), .{
        .label = "Edges",
        .columns = &.{
            .{ .id = "edge", .label = "EDGE" },
            .{ .id = "city", .label = "CITY" },
            .{ .id = "latency", .label = "MS", .@"align" = .end },
        },
        .rows = &rows,
        .selected = .{ .choice = &state.region },
    }, .{ .tag = "monitor edges" });
}

const hosts = [_][]const u8{ "EUW1-A", "EUW1-A", "EUW1-B", "EUW1-C" };

fn drawHosts(state: *const State) void {
    const feed = state.feeds.getPtrConst(state.selected);
    const area = kit.sideways(@src());
    defer area.deinit();
    var cells: [hosts.len][5]totemui.readouts.table.Cell = undefined;
    var rows: [hosts.len]totemui.readouts.table.Row = undefined;
    for (&rows, &cells, hosts, 0..) |*row, *cell, zone, i| {
        const index: f64 = @floatFromInt(i);
        const seed: f64 = @floatFromInt(@as(usize, @backingInt(state.selected)) * 9 + i);
        cell.* = .{
            .{ .text = kit.print("{s}-0{d}", .{ state.selected.name(), i + 1 }) },
            .{ .text = zone },
            .{ .text = kit.print("{d:.0}%", .{feed.latest() * (0.8 + index * 0.08)}) },
            .{ .text = kit.print("{d:.0}%", .{40 + noise(seed) * 40}) },
            .{ .text = if (feed.down > 0) "0 D" else kit.print("{d} D", .{12 + i * 7}) },
        };
        row.* = .{ .id = cell[0].text, .cells = cell };
    }
    _ = totemui.table(@src(), .{
        .label = "Hosts",
        .columns = &.{
            .{ .id = "host", .label = "HOST" },
            .{ .id = "zone", .label = "ZONE" },
            .{ .id = "cpu", .label = "CPU", .@"align" = .end },
            .{ .id = "mem", .label = "MEM", .@"align" = .end },
            .{ .id = "up", .label = "UP", .@"align" = .end },
        },
        .rows = &rows,
        .om = .{ .rules = true },
    }, .{});
}

fn drawRules(state: *State) void {
    const rule = &state.rule;
    _ = totemui.fader(@src(), .{
        .label = "ALERT ABOVE",
        .value = &rule.limit,
        .default_value = 85,
        .om = .{ .label = .on, .value = .{ .with = .{ .om = .{ .unit = .{ .text = "%" } } } }, .scale = .on },
    }, .{ .tag = "monitor limit" });
    _ = totemui.stepper(@src(), .{
        .label = "FOR AT LEAST",
        .value = &rule.minutes,
        .min = 1,
        .max = 30,
        .format = inMinutes,
        .om = .{ .label = .on },
    }, .{});
    _ = totemui.dropdown(@src(), .{
        .label = "SEND TO",
        .value = &rule.channel,
        .options = &.{
            .{ .id = "page", .label = "ON-CALL PAGER" },
            .{ .id = "chat", .label = "TEAM CHAT" },
            .{ .id = "mail", .label = "EMAIL" },
        },
        .om = .{ .label = .on },
    }, .{});
    _ = totemui.toggle(@src(), .{
        .label = "ENABLED",
        .checked = &rule.enabled,
        .om = .{ .label = .on, .state = .on },
    }, .{});
    const save = totemui.button(@src(), .{ .action = "SAVE RULE" }, .{ .tag = "monitor save" });
    if (save.clicked != null) state.save(timeOfDay());
}

fn inMinutes(arena: std.mem.Allocator, value: f64) std.mem.Allocator.Error![]const u8 {
    return arena.print("{d} MIN", .{value});
}

fn drawConfirmation(state: *State) void {
    const dialog = totemui.dialog(@src(), .{
        .title = kit.print("RESTART {s}", .{state.selected.name()}),
        .tone = .danger,
        .open = &state.asking,
        .actions = .init(state, drawAnswers),
    }, .{}) orelse return;
    defer dialog.deinit();
    text.paragraph(@src(), "Requests in flight will be dropped. It takes about five seconds.", .{
        .color = theme.tone(.paper),
        .line = 16,
    }, .{});
}

fn drawAnswers(state: *State, _: totemui.readouts.dialog.Reading) void {
    const cancel = totemui.button(@src(), .{ .action = "CANCEL" }, .{});
    const restart = totemui.button(@src(), .{ .action = "RESTART" }, .{ .tag = "monitor confirm" });
    if (restart.clicked != null) state.restart(timeOfDay());
    if (cancel.clicked != null or restart.clicked != null) state.asking = false;
}

fn drawPalette(state: *State) void {
    const dialog = totemui.dialog(@src(), .{ .title = "COMMANDS", .open = &state.palette }, .{}) orelse return;
    defer dialog.deinit();
    const fixed = [_]Command{
        .{ .id = "restart", .label = kit.print("RESTART {s}", .{state.selected.name()}), .group = "ACTIONS", .keywords = "reboot" },
        .{ .id = "live", .label = if (state.live) "PAUSE UPDATES" else "RESUME UPDATES", .group = "ACTIONS", .keys = &.{"P"}, .face = .green },
        .{ .id = "overview", .label = "SHOW OVERVIEW", .group = "VIEWS" },
        .{ .id = "map", .label = "SHOW MAP", .group = "VIEWS" },
        .{ .id = "hosts", .label = "SHOW HOSTS", .group = "VIEWS" },
        .{ .id = "rules", .label = "SHOW RULES", .group = "VIEWS" },
    };
    const all = std.enums.values(Service);
    var commands: [fixed.len + all.len]Command = undefined;
    commands[0..fixed.len].* = fixed;
    for (commands[fixed.len..], all) |*command, service| {
        command.* = .{ .id = service.name(), .label = service.name(), .group = "SERVICES" };
    }
    const menu = totemui.commandMenu(@src(), .{
        .label = "Commands",
        .commands = &commands,
        .width = null,
        .auto_focus = true,
    }, .{ .tag = "monitor palette" });
    if (menu.selected) |id| state.run(id);
}

/// The time in UTC, such as 13:02:10.
fn timeOfDay() []const u8 {
    const seconds: u64 = @intCast(@max(0, @divFloor(dvui.realTime(), std.time.ns_per_s)));
    const now = (std.time.epoch.EpochSeconds{ .secs = seconds }).getDaySeconds();
    return kit.print("{d:0>2}:{d:0>2}:{d:0>2}", .{ now.getHoursIntoDay(), now.getMinutesIntoHour(), now.getSecondsIntoMinute() });
}

const testing = std.testing;

test "groups list the services in the order of the enum" {
    var next: usize = 0;
    for (groups) |group| for (group.services) |service| {
        try testing.expectEqual(next, @backingInt(service));
        next += 1;
    };
    try testing.expectEqual(std.enums.values(Service).len, next);
}

test "the history starts the same everywhere and stays in percent" {
    const state: State = .{};
    for (std.enums.values(Service)) |service| {
        for (state.feeds.getPtrConst(service).load) |load| try testing.expect(load > 0 and load <= 99);
    }
    try testing.expectApproxEqAbs(34, sample(.gateway, 0), 1e-9);
    // The same numbers as in React.
    try testing.expectEqual(2, requests[0][0]);
}

test "a second adds a sample" {
    var state: State = .{};
    const before = state.feeds.get(.api).load;
    for (0..14) |_| state.advance(1.0 / 15.0, "");
    try testing.expectEqual(points, state.time);
    state.advance(1.0 / 15.0, "");
    try testing.expectEqual(points + 1, state.time);
    try testing.expectEqualSlices(f64, before[1..], state.feeds.get(.api).load[0 .. points - 1]);
    // A slow frame does not lose time.
    state.advance(3, "");
    try testing.expectEqual(points + 4, state.time);
}

test "a restart takes five seconds and says so" {
    var state: State = .{ .selected = .cache };
    state.restart("");
    try testing.expectEqual(.down, state.health(.cache));
    try testing.expectEqualStrings("RESTARTING", state.journal.latest());
    state.advance(4, "");
    try testing.expectEqual(0, state.feeds.get(.cache).latest());
    try testing.expectEqual(.down, state.health(.cache));
    state.advance(1, "");
    try testing.expectEqualStrings("BACK UP", state.journal.latest());
    state.advance(1, "");
    try testing.expectEqual(.ok, state.health(.cache));
    try testing.expect(state.feeds.get(.cache).latest() > 0);
}

test "a spike raises an alarm until it is dismissed" {
    var state: State = .{ .rule = .{ .limit = 80 } };
    var alarmed = false;
    for (0..60) |_| {
        state.advance(1, "");
        const service = state.alarm() orelse continue;
        alarmed = true;
        state.quiet = service;
        try testing.expect(state.alarm() != service);
    }
    try testing.expect(alarmed);
}

test "commands open services and views, and close the palette" {
    var state: State = .{ .palette = true };
    state.run("CACHE");
    try testing.expectEqual(.cache, state.selected);
    try testing.expect(!state.palette);
    state.run("map");
    try testing.expectEqual(.map, state.view);
    state.run("rules");
    try testing.expectEqual(.rules, state.view);
    state.run("live");
    try testing.expect(!state.live);
    state.run("restart");
    try testing.expect(state.asking);
    state.save("13:00:00");
    try testing.expectEqualStrings("LOAD ABOVE 85% FOR 5 MIN ON", state.journal.latest());
}

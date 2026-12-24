//! TOTEMui for Zig: pixel-sharp instruments for native apps, drawn with DVUI.
//!
//! Every component is a function that draws one frame of itself:
//!
//!     _ = totemui.fader(@src(), .{ .label = "GAIN", .value = &gain }, .{});
//!
//! The arguments are the call site, the component's `Props` and the usual `dvui.Options` for
//! placement, tags and accessibility. Signals return what happened, and so do the readouts
//! that people can act on, `alert` and `table`. `panel` and `dialog` return a container that you close
//! with `deinit`. The other readouts return nothing.
//! The types of a component live in its namespace, such as `totemui.signals.fader.Props`.

/// The DVUI that this library was built with. Use this one: a second copy in your build would
/// have a window of its own.
pub const dvui = @import("dvui");

pub const theme = @import("theme.zig");
pub const readouts = @import("readouts.zig");
pub const signals = @import("signals.zig");

// The shared vocabulary.
const types = @import("types.zig");
pub const AxisRange = types.AxisRange;
pub const Caption = types.Caption;
pub const Commit = types.Commit;
pub const Curve = types.Curve;
pub const Face = types.Face;
pub const Figure = types.Figure;
pub const Interval = types.Interval;
pub const LatLon = types.LatLon;
pub const Orientation = types.Orientation;
pub const Part = types.Part;
pub const Point = types.Point;
pub const Region = types.Region;
pub const Regions = types.Regions;
pub const Result = types.Result;
pub const Source = types.Source;
pub const Tone = types.Tone;
pub const LogLevel = @import("internal/levels.zig").LogLevel;

/// The countries that a globe knows, from west to east.
pub const countries = @import("countries.zig").all;

// Time, state and the keyboard.
const clock = @import("clock.zig");
pub const Clock = clock.Clock;
pub const Fps = clock.Fps;
pub const local = @import("state.zig").local;
const bindings = @import("bindings.zig");
pub const Chord = bindings.Chord;
pub const focusWithin = bindings.focusWithin;
pub const pressed = bindings.pressed;
pub const shortcut = bindings.shortcut;

// Depth.
const depth = @import("parallax.zig");
pub const ParallaxInput = depth.Input;
pub const layer = depth.layer;
pub const parallax = depth.parallax;

/// Building blocks for components of your own.
pub const kit = @import("kit.zig");

// Signals. `toggle` is React's `Switch`: `switch` is a keyword.
pub const button = signals.button.draw;
pub const commandMenu = signals.command_menu.draw;
pub const dropdown = signals.dropdown.draw;
pub const encoder = signals.encoder.draw;
pub const envelope = signals.envelope.draw;
pub const fader = signals.fader.draw;
pub const optionRow = signals.option_row.draw;
pub const piano = signals.piano.draw;
pub const rangeSelector = signals.range_selector.draw;
pub const scrubber = signals.scrubber.draw;
pub const selector = signals.selector.draw;
pub const stepGrid = signals.step_grid.draw;
pub const stepper = signals.stepper.draw;
pub const toggle = signals.toggle.draw;
pub const tabs = signals.tabs.draw;
pub const textInput = signals.text_input.draw;
pub const transport = signals.transport.draw;
pub const tree = signals.tree.draw;
pub const triggerPad = signals.trigger_pad.draw;
pub const wheelSelector = signals.wheel_selector.draw;
pub const xyPad = signals.xy_pad.draw;

// Readouts.
pub const alert = readouts.alert.draw;
pub const binding = readouts.binding.draw;
pub const blip = readouts.blip.draw;
pub const callout = readouts.callout.draw;
pub const chart = readouts.chart.draw;
pub const chatOutput = readouts.chat_output.draw;
pub const chip = readouts.chip.draw;
pub const controls = readouts.controls.draw;
pub const counter = readouts.counter.draw;
pub const dataTag = readouts.data_tag.draw;
pub const delta = readouts.delta.draw;
pub const dialog = readouts.dialog.draw;
pub const eventLanes = readouts.event_lanes.draw;
pub const faceKeys = readouts.face_keys.draw;
pub const frequencyTag = readouts.frequency_tag.draw;
pub const globe = readouts.globe.draw;
pub const grid = readouts.grid.draw;
pub const header = readouts.header.draw;
pub const heatmap = readouts.heatmap.draw;
pub const ideaWheel = readouts.idea_wheel.draw;
pub const label = readouts.label.draw;
pub const live = readouts.live.draw;
pub const log = readouts.log.draw;
pub const marker = readouts.marker.draw;
pub const meter = readouts.meter.draw;
pub const movementTrail = readouts.movement_trail.draw;
pub const panel = readouts.panel.draw;
pub const playhead = readouts.playhead.draw;
pub const scale = readouts.scale.draw;
pub const scope = readouts.scope.draw;
pub const sparkline = readouts.sparkline.draw;
pub const spectrum = readouts.spectrum.draw;
pub const stateLamp = readouts.state_lamp.draw;
pub const status = readouts.status.draw;
pub const table = readouts.table.draw;
pub const time = readouts.time.draw;
pub const timeAxis = readouts.time_axis.draw;
pub const value = readouts.value.draw;
pub const waveform = readouts.waveform.draw;
pub const wheelSlot = readouts.wheel_slot.draw;

test {
    const std = @import("std");
    std.testing.refAllDecls(@This());
    _ = @import("internal/access.zig");
    _ = @import("internal/anchor.zig");
    _ = @import("internal/contract.zig");
    _ = @import("internal/dial.zig");
    _ = @import("internal/entry.zig");
    _ = @import("internal/fold.zig");
    _ = @import("internal/gesture.zig");
    _ = @import("internal/identity.zig");
    _ = @import("internal/keys.zig");
    _ = @import("internal/number.zig");
    _ = @import("internal/plot.zig");
    _ = @import("internal/position.zig");
    _ = @import("internal/range.zig");
    _ = @import("internal/ring.zig");
    _ = @import("internal/roving.zig");
    _ = @import("internal/sphere.zig");
    _ = @import("internal/target.zig");
    _ = @import("internal/timeline.zig");
    _ = @import("internal/trace.zig");
    _ = @import("kit/wrap.zig");
    _ = @import("kit/wheel.zig");
}

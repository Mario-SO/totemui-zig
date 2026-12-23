# From React to Zig

[totemui-react](https://github.com/Mario-SO/totemui-react) is the source of truth for features,
geometry and behavior.

## Concepts

| React | Zig |
| --- | --- |
| `<Fader label="GAIN" />` | `totemui.fader(@src(), .{ .label = "GAIN", .value = &gain }, .{})` |
| `<Switch />` | `totemui.toggle` (`switch` is a keyword) |
| Controlled `value` + `onValueChange` | `.value = &gain`, and `result.changed` |
| Uncontrolled `value` | `.value = totemui.local(@src(), f64, 70)` |
| `onCommit(value, edit)` | `if (result.commit) \|commit\|` with `.value` and `.source` |
| `onClick` | `if (result.clicked) \|source\|` |
| `om={{ scale: true }}` | `.om = .{ .scale = .on }` |
| `om={{ value: { format } }}` | `.om = .{ .value = .{ .with = .{ .format = ... } } }` |
| `om={{ value: r => <X /> }}` | `.om = .{ .value = .{ .custom = .init(&state, drawX) } }`, or `.plain(drawX)` |
| `om={false}` | Every part `.off` |
| `om={{ unit: '%' }}` | `.om = .{ .unit = .{ .text = "%" } }` |
| `above`, `leading`, `trailing`, `below` | `.regions = .{ .below = .plain(drawNote) }` |
| `ReactNode` children | Draw between `init` and `deinit`, or a region |
| `Reading` types | The same fields, in `totemui.signals.fader.Reading` |
| String unions | Enums |
| `T \| undefined` | `?T = null`, documented as "the default" |
| `RangeError` | A panic. See [Errors](ARCHITECTURE.md#errors) |
| `useBindings({ 'Mod+S': save })` | `if (totemui.shortcut("Mod+S", .{})) save()` |
| `useBindings(map, ref)` | `.{ .when = totemui.focusWithin(before) }` |
| `createClock()`, `clock.subscribe` | `Clock.init(.fps15)`, `clock.tick(.motion)` |
| `<ParallaxContext>`, `<Layer d={1}>` | `totemui.parallax`, `totemui.layer(.., .{ .depth = 1 }, ..)` |
| `--tt-*` custom properties | `totemui.theme.set(tokens)` and a deferred restore |

## The DOM

| React | Here |
| --- | --- |
| `className`, `style` | `dvui.Options` for placement; tokens for color |
| `id`, `data-*` | `Options.tag` |
| `aria-label`, `role` | `Options.label`, `Options.role`, through AccessKit |
| `tabIndex`, `autoFocus` | `Options.tab_index`, `dvui.focusWidget` |
| `ref` | `Options.data_out` |
| `name`, form submit and reset | None. The value is in your own state |
| Server rendering, hydration | None |
| `forced-colors` | None. Set tokens with more contrast |
| `prefers-reduced-motion` | `dvui.reduce_motion` |
| Media and container queries | Compare `dvui.parentGet().data().contentRect().w` |
| Device orientation | The host passes the angles: `.input = .{ .tilt = ... }` |

## Known differences

- A standalone `Label` has 1px of tracking. React uses 0.75px, and DVUI places glyphs on whole pixels.
- Browsers put a line's baseline on half a pixel at 2x. Here it stays on whole ones, half a pixel higher.
- Clicking the text of a switch's label does not flip the switch.
- A decorative `layer` mutes TOTEMui's controls. DVUI's own widgets on it still react.
- `Scope` takes `.selection`, a pointer, for `selected` and `onSelectedChange`, and a `.clock` to share.
- The `lines` of a `Callout` are a struct: `.{ .first = "NOW", .second = "0" }`.
- An `XYPad` is two sliders, as in React. Its `tag`, `data_out` and `tab_index` belong to the horizontal one.
- Circles of plots and dials are one device pixel wide and not antialiased. Markers sit on whole pixels.
- A fading `MovementTrail` always fades. WebKit ignores the CSS filter that does it in React.
- `Dropdown` opens its own list, styled as in browsers that can style a `<select>`. React leaves others,
  and phones, with their native picker.
- `TextInput` and `CommandMenu` edit through DVUI: there is no undo, and the caret does not blink.
  `maxLength` is the size of the buffer, and a form's `onSubmit` is `result.submitted`.
- `Tabs` have no `children`. Draw the content of the selected tab between `tabs` and `deinit`.
  They scroll when `.expand = .horizontal` leaves them too little room.
- The `expanded` of a `Tree` is `.{ .initially = ids }`, or `.{ .now = ids }` with `result.toggled` for
  `onExpandedChange`. It names one branch, and your code adds or removes it.
- The width variables of a `Tree` and a `CommandMenu` are `.width`. `--tt-dropdown-arrow` is `.arrow`.
- `Piano` has no callbacks. `result.events` lists the `onNoteOn` and `onNoteOff` of a frame, in order. A piano
  that you stop drawing cannot release its notes: disable it for a frame first.
- `Chart` takes `.cursor = .{ .live = &index }` for `cursor` and `onCursorChange`. Its legend does not wrap.
- The `value` of a `StepGrid` is rows of your own memory, which the grid writes into. A commit points to the same rows.
- `--tt-waveform` and `--tt-spectrum` are the `.tone` of `Waveform` and `Spectrum`. `--tt-playhead-height` is
  the `.height` of a `Playhead`.
- The `clock` of a `TimeAxis` is `.{ .at = milliseconds }`.
- The `title` of a `Heatmap` cell is a DVUI tooltip.
- Where CSS centers something on half a pixel, such as the playhead of a `StepGrid` with even cells, it goes
  to the whole pixel before.
- The gallery's FPS menu is a boxed `Dropdown`. React strips it down to a line of text with CSS.

## Checklist for a component

1. Read the `.tsx`, its `.css` and its specimen in `src/demo`.
2. `Props`: the same names in snake_case, the same defaults. Union types become enums. Pointers for values
   that the component writes.
3. A field that a parent sets to another default is optional, and null means "the default".
   Search the React source for `?? ` and `{...props}` in parents to find them.
4. `Reading`: the same fields.
5. `Om`: `types.Part`, `Caption` or `Figure`. Props that the parent supplies go through `types.Owned`.
6. Geometry: the CSS numbers, in whole pixels, as named constants.
7. Keyboard, pointer, wheel, Escape, disabled, focus ring, in the order React handles them.
8. Role, name and value for assistive technology.
9. Every `RangeError` becomes a check through `contract`.
10. Unit tests for the maths, an interaction test for the behavior, a specimen for the gallery.
11. Compare a screenshot with React, with all parts on, and in every layout and orientation.

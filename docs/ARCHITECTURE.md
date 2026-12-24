# Architecture

```
src/
  root.zig        The public API. Declares all 61 components.
  theme.zig       Design tokens, the bundled font, a matching DVUI theme.
  types.zig       Shared vocabulary: Tone, Part, Region, Result, Commit.
  countries.zig   The countries that a globe knows. Generated.
  clock.zig       One low, steady beat for everything that moves.
  bindings.zig    Keyboard shortcuts.
  parallax.zig    Layers that shift under the pointer.
  state.zig       Values that live with a widget.
  readouts/       One file per readout.
  signals/        One file per signal.
  kit/            The public building blocks, `totemui.kit`.
  internal/       The rest of what the components are made of. Not public.
examples/gallery/ The gallery: a catalog with a specimen per component, and whole compositions.
tests/            Interaction tests, in a window that nobody sees.
tests/consumer/   An app with the README's quickstart, which CI builds as a package of its own.
tools/            The screenshot tool.
```

Dependencies point one way: signals use readouts, both use `kit/` and `internal/`, and
nothing in `src/` knows about the gallery.

## A component is a function

DVUI is immediate mode, so there are no objects to keep. `draw(src, props, opts)` handles this frame's
events, paints, and returns. What must survive the frame is a gesture, focus or a scroll remainder;
that is stored by DVUI under the widget's id (`dvui.dataGetPtrDefault`). Your values stay yours, behind
the pointer you pass.

Every component file has the same declarations: `Props`, `Om`, `Reading`, `draw`, and for signals
`Result`. Its pure maths is tested at the bottom of the file.

### Ids and what they point to

The choices write the id of an item into your value: `value` of `Dropdown`, `Selector`, `Tabs` and
`WheelSelector`, `selected` of `Tree` and `Table`, `selection` of `Scope` and `Globe`. That is the slice from the
`options` or `rows` of this frame, not a copy, because nothing here owns memory. So ids must live as long
as the value does. In one list they are unique, like React keys: two items with one id are one widget to DVUI.

Between frames a component keeps a hash of an id, never the slice. Items take their widget ids from
their ids too, so focus and presses stay with an item when a list is sorted or filtered.

## `kit/`

What an app may use for components of its own, as `totemui.kit`. A change to a signature here breaks
users.

| File | Job |
| --- | --- |
| `layout` | Rows and columns with gaps, alignment and wrapping, as in CSS flex |
| `control` | The focusable part of a signal: events in logical pixels, focus ring, double click |
| `pixels` | The painter: whole logical pixels, dithers, pixel art |
| `text` | Text in CSS line boxes |
| `art` | Pixel art, and the library's own pictures |

`wheel` (scrolling as steps, for `control`) and `wrap` (line breaking, for `text`) lie beside them but are
not exported. `kit/` imports nothing from `internal/`.

## `internal/`

| File | Job |
| --- | --- |
| `frame` | The shell of every component: regions, and which options go where |
| `part` | Draws an optional part: caption, configured readout or custom region |
| `fit` | Components with a width of their own that shrink with their parent, and text cut short |
| `dim` | The theme of a disabled control, mixed with ink |
| `identity` | Widget ids and hashes from the ids of items |
| `entry` | A line of editable text, on DVUI's text entry |
| `pick` | Items of a list that leave the keyboard where it is |
| `roving` | The one tab stop of a group, and where its arrow keys lead |
| `gesture` | One edit from start to commit, with Escape and slow drags |
| `keys` | The keys of a slider, as in a range input |
| `plot` | Several small controls on one plot: the pointer goes to the plot, the keyboard to them |
| `fold` | Text without regard to case, for searches |
| `ring`, `anchor` | Crisp circles, and boxes centered on a point of a plot |
| `target` | A blip with its tag on a plot, which is a button if it can be picked |
| `sphere`, `world` | Places on Earth to pixels and back, and the land and borders. `world` is generated |
| `dial` | The country codes around a globe |
| `glyph` | Pixel art as a widget |
| `keycap` | The cap of a key |
| `range` | Steps, fractions, curves, ticks |
| `position`, `timeline`, `trace` | Projection of points, times and samples to pixels |
| `number`, `levels` | Number formats, log levels |
| `access` | Values and states for assistive technology |
| `contract` | What happens to invalid props |

## What DVUI has and we do not use

- `dvui.dropdown` is a menu: the focus moves into its list and follows the pointer, and it has no disabled
  options and no search by typing. A `<select>` keeps the focus, and `Dropdown` does as well.
- `dvui.focusGroup` enters at the item that had the focus last. A group of choices is entered at the
  selected one, and has Home and End. DVUI also ignores a group inside another. `roving` is only the
  arithmetic, so the components decide what a move selects in the frame of the key.
- `floatingWindow` with `.modal`: see [`dialog.zig`](../src/readouts/dialog.zig).

## Pixels

Everything is laid out in whole logical pixels, with the numbers of the original CSS. `Painter` snaps
each edge to a device pixel, so shapes stay sharp at any scale, and it batches a widget into one draw
call. DVUI's own shapes are antialiased; do not use them for artwork.

DVUI sizes fonts by the height of a capital M and snaps each glyph's advance. `text.Face` converts CSS
sizes and puts the baseline where a browser puts it.

`layout.Flex` learns the size of its content while drawing it, like any DVUI container. The first frame
of a new layout can be off; it asks for another one by itself.

## Memory and time

Strings and vertices for a frame come from DVUI's frame arena. Nothing else allocates.

Nothing repaints on its own either. Movement asks a shared `Clock` how much time to draw, and that
request is what schedules the next frame. An app without movement uses no CPU.

## Errors

React throws a `RangeError` for impossible props, such as a step that does not divide its range. Here the
maths returns an error, which tests can check, and the component panics with a message that names it:

    totemui.fader: expected finite min < max and a positive step that divides the range

These are mistakes in the program. Values that change at run time are clamped or snapped, as in React.
Validate settings that come from a file before you pass them.

## The version of DVUI

The latest release, 0.5.0, needs Zig 0.16. `build.zig.zon` pins a commit of its main branch that builds
with 0.17. Move to a release when one supports 0.17.

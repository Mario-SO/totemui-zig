# Contributing

You need Zig 0.17.1. `zig build check test` must pass before a commit. Run `zig build fmt` first.

## Adding a component

Every component already exists as a stub: its module, its function in `root.zig`, its entry in the
gallery's registry. Porting one touches these files and no shared ones, so several people can work at
the same time:

| File | |
| --- | --- |
| `src/signals/<name>.zig` or `src/readouts/<name>.zig` | The component. Replace the whole stub |
| `examples/gallery/specimens/<name>.zig` | Its specimen. Replace the whole stub |
| `tests/<name>.zig` | Interaction tests |
| `tests/all.zig` | One line, in alphabetical order |

1. Read the React original (`src/lib/**/<Name>.tsx` and `.css`), and the
   [checklist](docs/PORTING.md#checklist-for-a-component).
2. Copy the shape of a finished neighbor:

   | To port | Start from |
   | --- | --- |
   | A small readout | `readouts/state_lamp.zig` |
   | A plot | `readouts/sparkline.zig`, `readouts/meter.zig` |
   | A button or an on/off control | `signals/toggle.zig` |
   | A value that is dragged | `signals/fader.zig` |
   | A choice between options | `signals/selector.zig` |

3. The outline of `draw`:

   ```zig
   pub fn draw(src: std.lang.SourceLocation, props: Props, opts: dvui.Options) Result {
       // The shell. It draws the regions and takes the options that place the component.
       var frame: Frame(Reading) = .init(src, "Knob", props.regions, reading, frames.outside(opts));
       defer frame.deinit();
       // The focusable part takes the tag, the name and the tab index.
       var control: controls.Control = undefined;
       control.init(@src(), .{ .size = size, .disabled = props.disabled }, frames.inside(opts, props.label));
       defer control.deinit();
       while (control.next()) |input| switch (input) { ... };
       // Paint after the events, so that the picture is never a frame late.
       var painter: Painter = .init(control.wd.contentRectScale());
       painter.rect(0, 0, 4, 4, theme.tone(.blue));
       painter.finish();
       // Trailing and below receive the reading as it is now.
       frame.reading = props.read();
       return .{ ... };
   }
   ```

   A readout skips the control and passes `opts` to its frame.
4. Delete `pub const unfinished = true` from the component and from its specimen, together. A test
   checks that they agree.
5. Look at it: `zig build screenshot -- <name> out.png`, then with `maximal` for all optional parts.
   The picture has two pixels for each CSS pixel. Compare it with the React demo.

If two components need the same helper, put it in `src/internal/` with a test. Look there first:
[what each file does](docs/ARCHITECTURE.md#internal).

The specimen of a component keeps its settings in `State`, a struct with defaults. Give the optional
parts to `chrome.Parts`, and use `chrome.signal`, `chrome.optional` and `chrome.choices` for the settings.
State that other specimens show belongs in `shared.zig`. If your specimen has a tag, name it
`specimen-<name>`.

A view of the gallery, such as `templates/`, has a `root.zig` with `State` and `draw(state, shared)`, and
one file per composition.

## Style

- Names follow the Zig standard library. A file is `TitleCase.zig` only if it is itself a struct.
- Pass options as structs with defaults. Prefer an enum or a tagged union to a bool that needs a comment.
- Comments say why. Doc comments say what a caller cannot see from the name.
- Widgets in a loop need an `id_extra`.
- `switch` on enums without `else`, so that a new tag is a compile error.
- Allocate only from the frame's arena, `dvui.currentWindow().arena()`.
- Zig 0.17 idioms: `@splat`, not `**`; `@backingInt`; unmanaged containers; `arena.print`.
- Do not use an API that the standard library or DVUI has deprecated. Read the pinned DVUI in
  `zig-pkg/`; its documentation online describes another version.

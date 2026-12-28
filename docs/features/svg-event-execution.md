# SVG event execution

Embedded scripts stay disabled.

- Preserve script text and handler attributes as inert input.
- Never evaluate embedded JavaScript, fetch linked scripts or send tracking pings.
- Native links, keyboard focus, hit testing and accessibility work independently.
- Leave browser-only script expectations visible in the strict comparisons.

## Checks

- A script that requests a fill change leaves the original pixels.
- A click or key event does not execute handler source.
- A script URL cannot be used to activate a native link.
- A user click on an allowed link reaches the supplied SwiftUI URL handler.
- A click outside the link leaves the handler untouched.
- A link to a named view selects that viewport locally.
- Setting pointer-events to none on the front shape exposes the rear hit.
- A hidden subtree stays out of the accessibility tree.

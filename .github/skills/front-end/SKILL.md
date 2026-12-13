---
name: front-end
description: Apply the repository's lightweight HTML, CSS, and JavaScript approach when changing the streaming web interface.
---

# Front-end

## Current architecture

- The browser UI is intentionally minimal and framework-free. Use semantic HTML, plain CSS, and modern browser JavaScript.
- Keep reusable static pages and scripts in `src/Streaming/wwwroot`. The main control page is split into `index.html` and `index.js`; `schedule.html` currently contains its small page-specific style and script inline.
- Keep small, data-dependent pages generated from `src/Streaming/Program.cs` only when server-side values or data are required. Prefer static files for larger or reusable interfaces.
- Do not add a front-end framework, bundler, transpiler, package manager, or runtime dependency unless the existing approach can no longer meet a concrete requirement.
- Reuse the existing API endpoints instead of moving business rules into the browser. Keep the UI as a thin, readable client of the ASP.NET Core minimal API.

## HTML

- Use valid, semantic elements for their purpose: `button` for actions, `a` for navigation, `form` for submission, `label` with controls, and tables only for tabular data.
- Include `<!doctype html>`, `meta charset="utf-8"`, and a viewport declaration with `width=device-width, initial-scale=1` on every page.
- Give dynamic status regions an `aria-live="polite"` announcement where appropriate. Provide useful `aria-label` or `title` text for icon-only controls.
- Prefer native browser controls and native `<dialog>` for modal interactions. Preserve keyboard access and visible focus; do not implement custom controls when a native element is suitable.
- Keep default markup usable before JavaScript has completed loading. Do not depend on mouse-only interactions.

## Images/icons
  Prefer SVG icons for scalability and clarity. Provide meaningful `alt` text for images and `aria-label` for icon-only controls.
  Avoid using raster images for icons unless necessary. Optimize SVGs for performance and accessibility.
  Ensure icons are visually consistent and maintain a clear visual hierarchy.
  Use PNG format for raster images when necessary, and optimize them for performance and clarity.

## CSS

- Use small, local CSS blocks and readable class names. Prefer one shared page-level visual language over a component library.
- Continue using system fonts, the existing green accent (`#2d7d46`), restrained borders, and transparent neutral surfaces.
- Support both light and dark environments through `color-scheme: light dark` and system colors or suitable translucent colors.
- Build layouts with `flex`, `grid`, and `rem`-based spacing. Avoid fixed-width layouts and absolute positioning except for genuinely overlaid UI such as the upload lock.
- Keep content width bounded with `max-width`, while allowing the page to shrink to the viewport.
- Add responsive rules for narrow screens. Stack rows, avoid minimum widths that cause page-level horizontal scrolling, and use wrapping controls with comfortable touch targets.
- At mobile widths, tables and long values must remain readable. Allow names and metadata to wrap, and move or simplify secondary information before hiding it.
- Do not use `!important` to solve layout problems. Prefer clear selectors and cascade order.

## JavaScript

- Use plain modern JavaScript and direct DOM APIs. Keep code small and explicit; avoid abstraction that exists only to imitate a framework.
- Cache frequently used elements with a small helper and use `textContent` for untrusted values. Construct DOM nodes with `createElement` and `replaceChildren` when rendering server data.
- Never insert API, file, or user-provided values into `innerHTML`. The limited existing HTML escape helper is only for trusted option construction; prefer the DOM APIs for new rendering.
- Use `async`/`await` with `fetch` for API calls and surface failures in the existing visible status area. Do not silently report a failed request as successful.
- Preserve the existing shared-token convention: read `apiToken` from `localStorage`, send it as `X-Api-Token`, prompt once after a `401`, and retry once with the entered token.
- Use `FormData` for file uploads and `XMLHttpRequest` only where upload progress is required. Use JSON requests for ordinary API mutations.
- Debounce search input and guard asynchronous list rendering when older requests could overwrite newer results.
- Keep polling bounded and purposeful. Reuse the existing refresh intervals and avoid background work when the relevant state is idle.
- Write small feature-specific functions and colocate event wiring with the page that owns it. Keep module-level global state limited to state shared by that page.

## Internationalization

- Route browser-facing UI strings through `i18n.js` with `data-i18n`, `data-i18n-placeholder`, or `t(...)`.
- Add matching English and Dutch entries for every new label or message. Unknown browser languages fall back to English.
- Treat genres, recurrence data, paths, and other persisted values as data. Translate display labels only; never translate values sent to or received from the API.
- Keep server-generated page text in `MessageCatalog` rather than duplicating client translation logic.

## Mobile compatibility

- Test at narrow phone widths as well as desktop widths; a responsive breakpoint around `36rem` is established in the schedule page and is a suitable starting point.
- Ensure controls have enough padding to be operable by touch, and allow button and form groups to wrap or stack.
- Prevent horizontal overflow from controls, dialogs, tables, long file names, and status messages with `min-width: 0`, flexible widths, and `overflow-wrap: anywhere` where needed.
- Keep dialogs inside the viewport, using width constraints such as `min(...)` and `calc(...)`, and avoid fixed positioning for ordinary page content.
- Use mobile-friendly input types and native pickers (`email`, `date`, `time`, `search`, and file inputs) and appropriate `accept` attributes.
- Confirm that upload progress, confirmations, navigation, and destructive actions remain accessible on touch and keyboard-only devices.

## Verification

- Verify the affected flow in a real browser at desktop and narrow mobile viewport sizes.
- Check keyboard navigation, focus visibility, dialog behavior, text wrapping, light/dark appearance, and horizontal overflow.
- Exercise success, validation, unauthorized, and network-failure states for changed API interactions.
- Keep the API running under the existing ASP.NET Core launch configuration. Run the narrowest relevant .NET build or tests only when front-end changes are coupled to server code.
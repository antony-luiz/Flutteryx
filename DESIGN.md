# Flutteryx — design system

Source: "Menu DeviceDoc redesenhado" (Claude Design, 26/10/2026). Every screen,
dialog and new feature follows these rules. Tokens live in `lib/app/theme.dart`
(`Loom`, `LoomColors`); reusable pieces in `lib/app/ui_kit.dart`.

## Principles

- **Quiet, near-black, monochrome.** Panels share the window background and are
  separated by 1px borders, not by different fills.
- **One accent** (cyan, `oklch(0.78 0.11 210)` ≈ `#51CADE`) only for: selection
  (canvas outline + label, active list dot, rail bar), focus rings, links,
  progress, and values chosen in pickers. Never for decoration and never as an
  icon color (the active rail item gets a bar, not a cyan icon).
- **Green only for status** ("Salvo", ok). Amber = pending/warning, red = error
  — status only, never decorative.
- **Primary action is light**, not colored: `#e7e8ea` background, `#0c0d0f` text
  ("Executar", "Adicionar", "Salvar"). Secondary = transparent with `#24262b`
  border. Tertiary = plain `#9a9fa8` text ("+ Adicionar ação").
- **Everything clickable shows a hover fill** (`hover`, rounded 6–7). Tertiary
  "+ …" actions are `AddLink` (or `AddMenuLink` when they open a menu) from
  `ui_kit`, never a bare `InkWell` around text; a small clickable icon or text
  with `InkWell` gets `borderRadius` and a little padding so the fill shows.
  Disabled = greyed out, no hover.
- **Icons are neutral** (`#9a9fa8` / `#7a7f88` / `#6b7079`). Lists use small
  dots instead of colored icons: circle = page, square = component.
- **Mono for code-ish text**: paths, class names, sizes, counts, zoom, shortcuts
  (Geist Mono in the mock-up → Cascadia Mono / Consolas here).

## Icons

- **One icon set: Tabler outline** (`flutter_tabler_icons`, thin rounded
  stroke). Shared meanings live in `LoomIcons` (`lib/app/icons.dart`); use
  `TablerIcons.*` for one-offs and add to `LoomIcons` when a meaning repeats
  (same meaning = same icon everywhere: rail, command palette, menus, dialogs).
- The whole editor UI (`lib/features`, `lib/app`) is Tabler since 30/11/2026:
  no Material `Icons.*` or Font Awesome. Exceptions: the widget icons of the
  "Adicionar" tab and the canvas (`widget_icons.dart`, the user's icons in
  `icon_picker.dart` and `lib/core`, which mirror the user's Flutter code) and
  brand logos (Font Awesome).
- Pick the icon by what the place does (Depurar = play, Versões = git-branch),
  never a vague one; two places never share an icon.
- Sizes (always these, never bigger "to look nicer"):

  | Where | Icon | Box |
  |---|---|---|
  | Rail | 18 | 38×38, radius 9 |
  | Top bar, `Segmented`, side panel toolbars (`iconSegments`, `PanelIconButton`) | 15 | 24×24 / segment height 26 |
  | Lists, menus, `ListTile` | 16 | — |
  | Inline with 12px text | 14 | — |
  | Big empty-state icon | 22 | — |

  Color `textSecondary` (`textMuted` inside a `Segmented`), hover `textStrong`.
  **Active = `textStrong` icon on the `selected`/`segment` fill, never a cyan
  icon**; the cyan accent marks it only with a bar or a dot. Status icons may
  use green/amber/red.
- Icons that sit side by side (devices in the top bar, a `Segmented`) must look
  the same size. Keep the chosen glyph; when one draws smaller than its
  neighbours, raise only its size (the top bar's `crop` = 17 next to devices at
  15). Check them in a zoomed screenshot.
- Rail pattern: active = `selected` fill (radius 9) + `textStrong` icon, no
  accent bar; hover = `selected` fill. Every icon-only button
  has a tooltip.

## Tokens

| Token | Hex | Use |
|---|---|---|
| `bg` / `surface` | `#0c0d0f` | window, panels, rail, top bar |
| `canvas` | `#0a0b0c` + dots `#17191c` every 18px | canvas background |
| `surface2` | `#111215` | inputs, cards, segmented controls, popups |
| `hover` | `#16181b` | hover |
| `selected` | `#17191d` | selected list/rail item |
| `segment` | `#1f2125` | active segment |
| `border` | `#1b1d21` | panel separators, inputs |
| `borderStrong` | `#24262b` | buttons, popups, dividers in toolbars |
| card border | `#1f2125` | `LoomCard` |
| `text` | `#e7e8ea` | body text, primary button bg |
| `textStrong` | `#f3f4f5` | selected item text |
| `textSecondary` | `#9a9fa8` | secondary text, icons, tertiary buttons |
| `textMuted` | `#7a7f88` | section headers, captions |
| `textDim` | `#5c6068` | paths, hints, shortcut chips |
| `accent` | `#51cade` | see principles |
| `success` | `#61d19a` | status dot |
| `warning` / `error` | `#e3b341` / `#e5675f` | status |

## Light theme

Same layout and rules with the light tokens (`lightColors` in theme.dart).
The user switches theme in Configurações (no toggle in the top bar).

| Token | Dark | Light |
|---|---|---|
| `bg` / `surface` | `#0c0d0f` | `#ffffff` |
| `canvas` / dots | `#0a0b0c` / `#17191c` | `#f3f3f5` / `#dcdde0` |
| `surface2` | `#111215` | `#f7f7f8` |
| `hover` | `#16181b` | `#f4f4f5` |
| `selected` | `#17191d` | `#f0f0f2` |
| `segment` / `cardBorder` | `#1f2125` | `#e6e7ea` |
| `border` | `#1b1d21` | `#ececee` |
| `borderStrong` | `#24262b` | `#e1e2e5` |
| `text` (also primary button bg) | `#e7e8ea` | `#17181b` |
| `textStrong` | `#f3f4f5` | `#111214` |
| `text2` (toolbar buttons, zoom) | `#c9ccd1` | `#3a3d43` |
| `item` (list text) | `#b4b8bf` | `#4a4d54` |
| `textSecondary` | `#9a9fa8` | `#5f636b` |
| `textMuted` | `#7a7f88` | `#6b6f77` |
| `textDim` | `#5c6068` | `#9a9da4` |
| `dotPage` / `dotComponent` | `#4a4e56` / `#3a3d44` | `#a9acb2` / `#c4c6cb` |
| `accent` | `#51cade` (oklch .78 .11 210) | `#0091b5` (oklch .6 .13 220) |
| `onAccent` | `#0a0b0c` | `#ffffff` |
| `code` (editor bg) | `#0e0f12` | `#fafafb` |

Widgets must read these via `LoomColors.of(context)` (never `Loom.text…`
constants directly), so both themes work. Syntax colors: `lib/app/code_theme.dart`.

## Type

- UI: Segoe UI (Geist in the mock-up), 13px body, 12–12.5px controls.
- Titles: 14px / 600, letter-spacing −0.01em (panel titles, inspector title).
  Page titles: 22px / 600.
- Section headers: 11px / 500, UPPERCASE, letter-spacing 0.04em, `textMuted`
  (`sectionHeaderStyle`, `SectionLabel`, `Section`).
- Mono: 10.5–12px (`monoStyle`).

## Shape and spacing

- Radius: 6 (segments, small), 7 (buttons), 8 (inputs, cards), 9 (rail items,
  segmented groups), 12 (dialogs).
- Top bar 48px; rail 56px with 38×38 items; left panel ~264px; inspector ~288px.
- Panel padding 14px; inspector sections 14×16px; list items 7×10px.

## Components (`lib/app/ui_kit.dart`)

- `Segmented` — pill group (devices Mob/Tab/Desk/Livre, panel tabs).
- `ControlGroup`, `VDivider` — toolbar groups (devices + zoom).
- `SectionLabel` — UPPERCASE header with optional count and −/+ toggle.
- `ListDot` — page (circle) / component (square) marker, accent when active.
- `StatusDot`, `KbdHint`, `LoomCard`, `DotGridPainter`.
- `SearchField` (editor/widgets.dart) — 32px, search icon, optional `KbdHint`.
- `Section` (editor/widgets.dart) — inspector section with UPPERCASE title.
- `LoomSwitch` — the on/off switch, always 42×26 (never a bare `Switch`);
  `LoomSwitchTile` — title, help and the switch at the end, the whole row
  toggles it (never `SwitchListTile`).

## Layout of the editor

- Top bar: grey logo mark + project name │ undo/redo (pages are picked in the Construir panel) —
  centered group (devices segmented │ − zoom% +) — status dot "Salvo", issues,
  device ▾ (outlined), Build (outlined), **Executar** (light).
- Rail: Tabler icons only (`LoomIcons`, size 18), tooltip labels, active =
  `selected` fill + `textStrong` icon (no accent bar), hover =
  `selected` fill; settings at the bottom.
- Left panel: see **Side panels** (icon views Páginas/Árvore, search toggle
  and filled `+`).
- Canvas: `canvas` background with dot grid, page frame with `borderStrong`
  border, selection 1px accent with a mono label tab; size/zoom in mono
  bottom-left.
- Inspector: see **Side panels** (category views Layout/Estilo/
  Dados/Ações/Avançado, widget name in the context divider); action cards
  (`LoomCard`: title 13/500, first block in `textMuted`, count in mono).

## Pages with sections

Every page whose content is split into sections — Configurações, Configurações
do app, Dados, Versões, and any new one — has the same shape:

- `SideNavLayout` (`lib/app/ui_kit.dart`): a 230px menu on the left (`surface`,
  1px right border, padding 10/18/10/10) with the page title (15/600), an
  optional help line (11.5 muted), groups by `SideNavSection` (UPPERCASE 11px),
  items by `SideNavItem` (icon 16 + label 13, `selected` fill when active,
  count or detail in mono on the right with `trailing`, names of classes and
  types with `monoLabel`) and "+ Adicionar …" by `SideNavAdd`.
- The section on the right: padding 28/24/28/24, content left-aligned with a
  max width (820 for forms, wider for tables and lists), starting with a
  `SectionPageHeader`: icon 22 (the same icon as its menu item) + title
  `headlineSmall` 600, buttons of the page in `actions` on the same line, a
  help line in `textMuted`, 18px before the content. Content in bordered
  blocks (`surface`, 1px border, radius 10, padding 16/14/16/16).
- Items the user creates (variables, data types, enums) are listed in the menu
  itself, not in a second list inside the section. Sub-tabs (`Segmented`) only
  for views of the same thing (Ícones · Tela de carregamento).
- Nothing chosen or nothing created: the section says in one sentence what it
  is and has the button that creates the first one.

## Side panels

Every narrow panel beside the canvas or a workspace — the Construir panel
(Páginas · Árvore), the inspector (widget properties), and any new one — has
the same compact shape (approved 01/12/2026, "Variação 2"). Pieces in
`lib/app/ui_kit.dart`: `PanelToolbar`, `iconSegments`, `PanelIconButton` /
`PanelIconBox`, `PanelDivider`; icons in `LoomIcons`.

- **Toolbar, one line** (`PanelToolbar`: 42px, padding 0×10, 1px `border`
  below), no title text:
  - left: a `Segmented` of icon views (`iconSegments`, segment padding 7–8).
    Each segment is a Tabler icon 15 with its name as tooltip; only the
    **active segment shows its label** next to the icon (12px).
  - right: `PanelIconButton`s 24×24 (radius 6, icon 15 in `textSecondary`,
    tooltip; `active` = `segment` fill for a toggle that is on, like search),
    at most three; more go into a `…` menu (`dots`, child `PanelIconBox`).
  - when the panel creates things, its main action is **one filled `+`**
    (`filled: true`: `text` background, `bg` icon) as the last button. It
    replaces any "Adicionar" tab. In Árvore it opens the widget picker **in
    place of the tree** (the `+` becomes `x`, Esc closes it, dragging to the
    canvas still works); in Páginas it is the Nova página / Novo componente menu.
  - search is a toolbar toggle (`search`) that shows the field above the list.
- **Construir follows the selection**: picking a widget on the canvas (click
  or right click) shows the Árvore (`canvasPicked`; the widget picker stays
  open if it is); a double click on a page or component in Páginas opens it and
  shows its Árvore (`revealInTree`, 400 ms like the tree).
- **Context divider** (`PanelDivider`): what the panel is showing (widget name
  + page class in mono) as 11px `textMuted` text and a 1px `border` line to the
  right edge. Inside a view the same divider (with a chevron to fold) separates
  groups — `Section` in the inspector, Páginas/Componentes with their count —
  instead of UPPERCASE headers or cards. In the tree the page's own row is the
  context.
- **Rows**:
  - lists/trees 24px, icon 14 + name 12, details (values, bindings) in
    `monoStyle` `textMuted`, indent 10 per level; selected row = `selected`
    fill only (no accent bar); event marker (`bolt`) right-aligned.
  - properties: label 12 `textSecondary` on the left, control on the right.
  - spacers (a `SizedBox` with only width or height, `spacerSize`) are a 14px
    row: dashed 14px line + the size in mono (accent when selected), tooltip
    "Espaço de N".
- **Inspector categories are views, not one long scroll**: Layout · Estilo ·
  Dados · Ações · Avançado (`InspectorTab`, `LoomIcons`
  `layoutTab`, `style`, `data`, `actions`, `advanced`). Every
  `Section` says its `tab`; a category with nothing for the widget is not
  offered; the chosen one stays while the selection changes (starts on
  Estilo). What goes where: size, alignment, padding, expansion, scroll,
  visibility rules and conditions → Layout; look, text and its style, borders, elevation, animations, variants →
  Estilo; list/table data,
  queries, text field value, validation, state, parameters → Dados; actions,
  on load, shortcuts → Ações; widget name, code, other properties, more
  options → Avançado. A new section picks one of these, never a new tab
  without the user's OK.
- Empty view: one short sentence + the button that fills it (AGENTS.md rule 20).

## Motion

One small set of animations for the whole editor (approved 01/12/2026). The
tokens are `LoomMotion` in `lib/app/theme.dart`; never a loose `Duration` or
`Curves.*` for something on screen. Light by design: only opacity and a 4px
move, no blur, no shadows animating, nothing repeating.

| Kind | Where | How |
|---|---|---|
| **State** | hover, press, the active segment of a `Segmented` | color change in `LoomMotion.fast` (120 ms), `AnimatedContainer` |
| **Tab switch** | every tab/`Segmented` that swaps content, side panel views (Páginas · Árvore · widget picker), inspector categories, sections of a `SideNavLayout`, rail workspaces, dialog tabs | `TabFade(tabKey: …)` around the content: fade in + rise 4px in `LoomMotion.tab` (160 ms). Keeps the child (state stays); `SideNavLayout` does it with `sectionKey` |
| **Balloon** | menus, dialogs, the command palette, popovers, tooltips | fade in `LoomMotion.popup` (150 ms), out `LoomMotion.popupOut` (100 ms). Menus: `popUpAnimationStyle: LoomMotion.popupStyle` on every `PopupMenuButton` / `showMenu`; `showGeneralDialog`: `transitionDuration: LoomMotion.popup` + `transitionBuilder: loomPopupTransition`; `showDialog` and `Tooltip` already match by default |

- One curve: `LoomMotion.curve` (easeOutCubic).
- Tooltips wait `LoomMotion.tooltipWait` (500 ms, set in the theme): don't
  pass `waitDuration` (only exception: the code editor's breakpoint gutter, 1 s,
  so it doesn't pop up while reading code).
- Selection changes, typing and data updates don't animate; scrolling to
  reveal a row uses `LoomMotion.tab` + `LoomMotion.curve`.
- A new kind of animation needs the user's OK and a new token here first.

## Workspaces

Construir, Código, Depurar and IA are workspaces, not pages with sections. A
side panel follows **Side panels** above; a full-width workspace has a top line with the rail icon 18
(`textSecondary`) + title 15/600 + status in 12 muted, actions on the right.

## Logo

`tool/make_icon.py` renders it from these tokens: dark tile `#0c0d0f` with a
`#24262b` ring, long stroke `#e7e8ea`, short stroke `#b4b8bf`, dot `accent`.
The editor's top bar shows only the mark, monochrome like the rail icons
(`LoomMark` in `title_bar.dart`: the same strokes and dot drawn in
`textSecondary`, 16px, no tile), in a 36px box centered over the rail; hover
fills it with `selected`; it is the "Voltar aos projetos" button. The colored
icon stays for the app icon, the splash and the start screens.

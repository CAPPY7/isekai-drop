# Isekai Drop — Design System

This document is the single source of visual rules for **Isekai Drop** across Android, iOS, macOS, Windows, and Linux. Every screen, dialog, sheet, and row follows these exact values.

## 1. Visual Character
- **Calm, quiet, utility-first** — inspired by LocalSend, AirDrop, and native system settings.
- **No gradients, no neon, no glows, no blur on ordinary cards, no decorative stripes, no pulsing dots, no emoji or sparkle icons.**
- **Surface contrast instead of boxes** — group related rows inside one solid card with subtle spacing and thin hairlines only *between* rows inside a group. Never nest a card or bordered box inside another card.
- **Shadows only for floating layers** — menus, dialogs, and bottom sheets may cast a light elevation shadow. Ordinary cards and list containers have `elevation: 0`.

## 2. Color Tokens

### Neutrals
| Token | Light | Dark | Usage |
| --- | --- | --- | --- |
| Background | `#F2F2F7` | `#161618` | Page canvas |
| Sidebar | `#EAEAEF` | `#1B1B1E` | Solid desktop left sidebar |
| Card / Surface | `#FFFFFF` | `#222226` | Primary grouped cards, nav bar |
| Raised / Control | `#E8E8EE` | `#2C2C31` | Quiet buttons, chips, inputs, device tiles inside a sheet |
| Divider | `#D8D8DE` | `#34343A` | Thin `0.6 px` hairlines between rows and sidebar edge |
| Text Primary | `#1C1C1E` | `#F5F5F7` | Headings, body, row titles |
| Text Muted | `#5A5A60` | `#A0A0A8` | Subtitles, hints, timestamps (≥ 5.8:1 contrast) |

### Single Brand Accent (Steel Blue)
| Token | Light | Dark | Usage |
| --- | --- | --- | --- |
| Accent (text / icon / active) | `#0066D6` | `#4DA3FF` | Links, active tab, icons, progress fill (≥ 4.8:1 on canvas & cards) |
| Primary Button Fill | `#0066D6` | `#0066D6` | Main action button fill with `#FFFFFF` label (**5.42:1** contrast) |
| Active Nav Indicator | `#0066D6` @ 12% | `#4DA3FF` @ 18% | Selected tab pill / sidebar row |

### Semantic Status (strictly for status & destructive actions)
| Token | Light | Dark | Usage |
| --- | --- | --- | --- |
| Success | `#146C31` | `#34C759` | Connected dot, completed transfers |
| Warning | `#8A4F00` | `#FFB340` | Slow 2.4 GHz hint, offline state, paused |
| Danger | `#C4161C` | `#FF6961` | Errors, Decline/Block/Remove destructive actions, key-changed warning |

## 3. Typography
- **Font family:** Bundled free `Inter` across platforms (clean, neutral, crisp legibility, supports `tabularFigures`) with weights `400`, `500`, `600`.
- **Numbers:** Use `FontFeature.tabularFigures()` for progress percentages, transfer speeds, file counts, file sizes, durations, and pairing codes so numbers never jitter.
- **Casing:** Always sentence case for headings, section labels, and buttons. No ALL-CAPS spaced labels.

| Role | Size | Weight | Usage |
| --- | --- | --- | --- |
| Headline | `24` | `600` | Top screen title (`Send`, `History`, `Settings`) |
| Title | `18` | `600` | AppBar titles, sheet/dialog titles, card headers |
| Body | `14` | `400` / `500` | Primary row text, paragraphs, buttons |
| Caption | `12` | `400` / `500` | Subtitles, metadata, timestamps, nav labels |

## 4. Spacing, Radii & Touch Targets
- **Spacing scale:** `4`, `8`, `12`, `16`, `24`, `32` (`IdSpacing.xs`, `sm`, `gap`, `md`, `lg`, `xl`).
  - Keep items inside a group tight (`8`–`12`).
  - Put generous breathing room between groups (`20`–`24`).
- **Corner radius scale:**
  - `10` (`IdRadii.sm` / `button`) — buttons, chips, inputs, icon tiles, sidebar rows
  - `14` (`IdRadii.card`) — cards, device tiles, inline transfer cards
  - `18` (`IdRadii.panel`) — bottom sheets, dialogs
- **Touch targets:** Minimum `48 × 48 dp` on Android (`44 × 44 pt` minimum on iOS).
- **Single-line critical buttons:** `Accept`, `Decline`, `Send`, `Cancel`, `Save` use `maxLines: 1`, `softWrap: false`, and stack vertically on very narrow widths or large text scales (`> 1.25×`).

## 5. Components & Interaction
- **Buttons:** One primary style (`FilledButton`, accent fill, white text) and one quiet style (`OutlinedButton` filled with Raised surface, no border; or `TextButton` for inline secondary actions). Destructive actions use the semantic Danger color.
- **Icons:** Material rounded/outlined icon set at consistent sizes (`18` inline/chip, `20`–`22` row/nav). No mixed visual weight or emoji.
- **Motion:** Short, calm ease-out transitions (`160 ms`–`260 ms`, `Curves.easeOutCubic`). No elastic bounce. Respect `MediaQuery.maybeDisableAnimationsOf(context)`.
- **Navigation:** Exactly 3 destinations — **Send**, **History**, **Settings**.
  - Mobile (`< 680 px`): bottom `NavigationBar` with active pill and gear icon for Settings.
  - Desktop (`≥ 680 px`): solid left sidebar (`224 px`) with app mark, clean network status line, and the 3 nav items.
- **Privacy & Ownership:** Never show `github.com`, `CAPPY7`, `iSujaykumar`, `"GitHub"`, or `"source code"` anywhere in the UI, About screen, or exported files.

# Floating bottom navigation bar — behaviour spec

Reference for re-implementing Streak+'s floating bottom nav bar in Jetpack
Compose (Kotlin). All values are copied from the current Flutter
implementation; nothing here is aspirational.

Source files:

- `lib/app/classic_nav_bar.dart` — the **default** style (`appStyle = 0`, "Classic")
- `lib/core/express/express_nav.dart` — Express style (`appStyle = 2`)
- `lib/core/minimal/minimal_nav.dart` — Minimal style (`appStyle = 1`), rail only
- `lib/app/home_shell.dart` — placement, EdgeBlur, scroll-driven compact, rails
- `lib/app/theme/app_theme.dart`, `lib/core/express/express_motion.dart`,
  `lib/core/express/express_type.dart` — theme + motion constants
- `lib/features/settings/state/settings_controller.dart` — `glassEffects`,
  `animations` defaults (both `true`)

Streak has three visual styles. The sections below describe **Classic** (the
default) in full, then list the differences for **Express**. Minimal has **no
bottom bar at all** on phones — see "Other styles".

---

## 0. Shared shell placement (both bottom-bar styles)

The bar is not a `BottomAppBar`; it is a floating widget in a `Stack` over the
tab content (`Scaffold(resizeToAvoidBottomInset: false)`).

- Horizontal: centred in the screen, intrinsic width (not full-bleed).
- Vertical: `bottom = viewPadding.bottom + 12` — i.e. 12 dp above the gesture
  / navigation-bar inset (`MediaQuery.viewPaddingOf(context).bottom`).
- Content scrolls **under** the bar; each page adds its own bottom padding
  (see §7).
- The whole nav bar is hidden on wide layouts: when
  `hasSideRail(context)` (width ≥ 640 dp on Android, or any roomy desktop
  window ≥ 640 dp) a **side rail** replaces it entirely. Only the bottom-bar
  behaviour is specified here; the rails are out of scope.
- Only one bar exists at a time; tabs are Today · Plan · Fuel · Wallet ·
  Insights (Plan/Fuel/Wallet are Plus additions; Wallet sits between Fuel and
  Insights). 4–5 items in practice.

---

## 1. Layout (Classic)

Constants from `classic_nav_bar.dart`:

| Property | Value |
|---|---|
| Bar height, normal | **64 dp** (`_tall`) |
| Bar height, compact | **50 dp** (`_short`) |
| Inner padding | **5 dp** on all sides (`_pad`) |
| Corner radius | `height / 2` → fully rounded stadium (32 dp normal, 25 dp compact) |
| Width | `slot × count + 2 × pad`, where `slot = clamp((screenWidth − 32 − 10) / count, 52, 78)` |

Worked example, 5 tabs on a 360 dp phone: `slot = (360 − 42) / 5 ≈ 63.6`,
bar width ≈ `63.6 × 5 + 10 ≈ 328`, leaving ~16 dp margins each side. With 4
tabs: `slot = (360 − 42) / 4 ≈ 79.5 → clamped to 78`, width = `78 × 4 + 10 =
322`, ~19 dp margins. The `−32` in the slot formula reserves ~16 dp per
side.

- **Background:** `BackdropFilter` blur σ = **22** (both axes), enabled only
  when the user setting `glassEffects` is on (default **on**). Over the blur,
  `surface` colour at alpha **0.70 dark / 0.78 light** (glass on) or
  **0.97** (glass off).
- **Border:** 1 dp `Border.all`, white at alpha **0.09 dark / 0.85 light**.
- **Shadow/elevation:** two stacked shadows (no real elevation):
  - black @ alpha **0.45 dark / 0.12 light**, blur **30**, offset **(0, 12)**
  - black @ alpha **0.30 dark / 0.06 light**, blur **4**, offset **(0, 1)**
- **Safe area:** the bar itself does not consume insets; it floats
  `viewPadding.bottom + 12` above the bottom edge, so the gesture strip stays
  clear. `resizeToAvoidBottomInset: false` on the Scaffold.
- **Edge fade behind the bar** (Classic only, drawn by the shell, not the
  bar): an `EdgeBlur` strip anchored to the bottom, height
  `104 + viewPadding.bottom`, σ = 12, shade 0.6. It renders two stacked
  backdrop-blur + gradient layers: a vertical gradient of `surface` colour
  with alphas `[0.82, 0.62, 0.38, 0.17, 0.05, 0.0]` at stops
  `[0, 0.2, 0.42, 0.64, 0.84, 1]`, each multiplied by `shade`. Blur layers
  only render when `glassEffects` is on; the gradient always renders. Its
  purpose is to fade scrolling content out before it reaches the bar.
  (If the custom edge-fade shader fails to load, a 6-strip fallback of
  per-strip `BackdropFilter`s is used — visually equivalent.)

### Scroll-driven compact mode

Any vertical `ScrollUpdateNotification` inside the shell drives a fold:

- `scrollDelta > 4` (scrolling down) → compact (short) bar.
- `scrollDelta < −4` (scrolling up) → full bar.
- Pixels at/near `minScrollExtent + 8` → always full bar.
- Non-drag scrolls (e.g. programmatic) are ignored.

Fold animation: **320 ms, `Curves.easeInOutCubic`** (`_fold` controller).
Interpolated values: `fold ∈ [0,1]` drives `slot × lerp(1 → 0.8)` and
`height = lerp(64 → 50)`. In compact mode the fold value also hides the text
labels (see §2).

---

## 2. Items (Classic)

Each item is a fixed-width cell of `slot` dp containing a centred `Column`:

- **Icon:** Lucide icon, size **21 dp** normally, lerped to **22 dp** in
  compact mode (`lerpDouble(21, 22, fold)`).
- **Label:** always in the tree (not hidden when inactive), `fontSize 10.5`,
  `height 1.1`, font weight **w700 when the selection lens is near**
  (`near > 0.5`) else **w600**, single line, `FittedBox(scaleDown)` so long
  labels shrink rather than wrap, padding `LTRB(3, 3, 3, 0)` → ~3 dp gap
  under the icon. In compact mode the label's height factor collapses to 0
  (`1 − fold`) and opacity goes to 0 at `fold ≥ ~0.56`
  (`opacity = (1 − fold × 1.8).clamp(0,1)`).
- **Colour:** `Color.lerp(muted, primary, near)` where
  `near = (1 − |lensPosition − itemIndex|).clamp(0, 1)` — i.e. the icon+label
  tint is the accent colour `primary` exactly under the lens and fades
  linearly to `muted` at distance ≥ 1 slot. `muted` = `#6B7280` light /
  `#9CA3AF` dark (from `AppTokens`); `primary` = the user's accent colour.
  Labels do **not** disappear on inactive tabs (unlike Express).
- **Cell scale:** `1 + 0.12 × near × press` — items subtly grow while the
  lens is over them during a press/drag.
- **Accessibility:** each cell is a `Semantics(button, selected, label)`
  node; there is no tooltip in the bottom bar (tooltips only on compact
  side-rail icons).

---

## 3. Selection indicator / "lens" (Classic)

This is the signature piece: **one shared pill that physically travels
between tabs** — it slides, stretches with velocity, and squashes on press.
It is not per-item colouring alone (though item tint also follows it).

Geometry (recomputed every frame from the unbounded `_lens` value, which is a
*fractional* tab index):

- Shape: stadium — `borderRadius = lensHeight / 2`.
- Height: `barHeight − 2 × pad + 6 × press` = 54 dp normal / 40 dp compact
  (grows 6 dp under press).
- Width: `slot × (1 + stretch + 0.1 × press)` where
  `stretch = clamp(|lensVelocity| / 14, 0, 0.28)` — the pill elongates up to
  +28 % while moving fast and relaxes as it settles. Under press it grows an
  extra 10 %.
- Centre x: `pad + slot × (lensValue + 0.5)` — the pill is centred on the
  fractional lens position, so during a drag it sits *between* tabs.

Colour (lerped by `press ∈ [0,1]`, `Curves.easeOut` of the press controller):

- Rest: `primary` at alpha **0.13 light / 0.20 dark**.
- Pressed: near-neutral — `black @ 0.06` light / `white @ 0.12` dark.
- Border: white at alpha `0.50 light / 0.06 dark`, plus `+0.25 × press` —
  the pill gains a bright rim while pressed.

Motion:

- `_lens` is an **unbounded** `AnimationController` driven by
  `SpringSimulation(SpringDescription(mass: 1, stiffness: 420, damping: 30))`
  — damping ratio ≈ 0.73, i.e. a quick settle with a small overshoot/ring.
  There is no fixed duration; settle time is roughly a few hundred ms.
- On a plain tap that changes tabs, the lens springs from its current
  (fractional) position to the target index — it does **not** teleport.
- While dragging, `_lens.value` is set directly to the finger's fractional
  position (see §6), so the pill tracks the finger 1:1 with zero lag.
- On release it springs to `round(lensValue)`.

---

## 4. Press feedback (Classic)

- There is **no tap-scale, no ripple, no ink** anywhere in the bar
  (`NoSplash.splashFactory` is set theme-wide, and the cells use a plain
  `GestureDetector`, not `InkWell`).
- Press feedback exists **only during the long-press drag**: a `_press`
  controller runs `forward()` over **220 ms `Curves.easeOut`** on
  long-press start and `reverse()` on release/cancel. While `press > 0`:
  - lens width `+10 %`, height `+6 dp`, colour lerps toward neutral,
    border brightens by `+0.25` alpha;
  - the item under the lens scales `1 + 0.12 × near × press`.
- A normal tap produces **no** visual press state — selection changes
  immediately on `onTapUp`.

---

## 5. Haptics

**None.** Neither nav bar emits any haptic or system sound on tap, drag,
tick, or selection. (The only `HapticFeedback` call in the app is
`selectionClick()` in the Focus timer — unrelated.) For a Compose port,
optionally add `LocalHapticFeedback` `performHapticFeedback` on selection,
but parity means silent.

---

## 6. Slide-to-select (Classic) — implemented

Yes, via **long-press then drag** (not touch-down-immediate):

1. **Long-press start** (`LongPressGestureRecognizer`, duration **220 ms**):
   `_press.forward()` (the press visuals above) and `_lens.value` jumps to
   the fractional tab under the finger:
   `((x − pad) / slot − 0.5).clamp(0, count − 1)`.
2. **Drag** (`onLongPressMoveUpdate`): `_lens.value` follows the finger's
   fractional position continuously — the lens tracks 1:1, items' `near`
   tint follows, and the lens stretches with velocity (see §3).
3. **Release or cancel** (`onLongPressEnd` / `onLongPressCancel` — same
   handler): `_press.reverse()`, spring `_lens` to `round(lensValue)`, and
   if the rounded target ≠ current tab, call `onSelect(target)` — i.e. the
   tab commits **on release**, not during the drag.
4. **Plain tap** (separate `TapGestureRecognizer.onTapUp`): computes the
   same fractional→rounded target and selects immediately if different. A
   tap shorter than 220 ms never triggers the lens drag.

There is **no per-tab haptic tick** while dragging (see §5). If the finger
never moves after the 220 ms long-press, release still rounds to the nearest
tab — which may differ from where the press started only if `_at` placed it
on a boundary.

---

## 7. FAB and content interaction

- **FAB:** the shared `AddFab` (icon-only "+" circle) adds bottom padding on
  narrow layouts so it clears the bar: **+72 dp** (classic), +74 dp (express),
  +20 dp (minimal — no bar anyway). The Scaffold's default FAB margin is
  16 dp, so the FAB's bottom edge sits ~88 dp above the screen bottom —
  just above the 64 dp bar whose top edge is at ~76 + inset. FAB is
  bottom-end; the centred bar rarely collides horizontally, but the lift is
  unconditional on narrow layouts.
- **Scrolling content bottom padding** (each tab page pads its own scroll
  view; values are *before* the safe-area inset, which `pagePadding` adds):
  - Classic lists (`classic_habit_list.dart`, settings, etc.): **104 +
    bottomClearance**, where `bottomClearance = 56` on narrow non-minimal
    layouts (room for the FAB) → typically **160 dp** + safe-area bottom.
  - Express lists: **128 + bottomClearance**.
  - The EdgeBlur strip (104 + inset tall) visually covers the last ~40 dp of
    that padding.
- Scrolling under the bar is intentional — content fades via EdgeBlur
  rather than being hard-clipped.

---

## 8. Reduce-motion behaviour

- The bars themselves **do not check** `MediaQuery.disableAnimations` — the
  lens spring, pill morphs, fold, and press animations run regardless.
- What *does* respect it: the app-level Settings → "animations" toggle
  (default on) forces `MediaQueryData.disableAnimations = true` for the whole
  app (`streak_app.dart`), which short-circuits the **page crossfade**
  (`FadeThrough` returns the child immediately) and a handful of other
  widgets that check it explicitly. The nav bar's own motion is unaffected.
- For Compose parity: gate the tab-content transition on the system
  animator-duration-scale / `LocalAccessibilityManager` if desired, but the
  bar can keep animating — matching current behaviour.

---

## Other styles — differences only

### Express (`appStyle = 2`) — `ExpressNavBar`

Same shell placement (centred, `bottom = inset + 12`, floating over content,
no EdgeBlur strip).

- **Container:** `padding = 7` all around; `Row(mainAxisSize.min)` of pills.
- **Bar chrome:** radius **34**; background = `alphaBlend(primary @ 0.22
  dark / 0.16 light, surface dark / white light)` — a translucent tinted
  glass, **no blur, no border**; one shadow: black @ **0.42 dark / 0.14
  light**, blur **26**, offset **(0, 10)**.
- **Items:** pill height **48**, radius **24**. Unselected: transparent bg,
  horizontal padding **15**. Selected: `primary` bg, padding **18** when a
  label is shown else **15**. Icon **21**, colour `onPrimary` selected /
  `onSurface` otherwise.
- **"Indicator":** there is **no shared sliding lens** — selection is a
  per-pill morph: each pill's `AnimatedContainer` animates bg + padding,
  the icon `AnimatedScale`s 1 → **1.06**, and the label `AnimatedSize`s
  open. Tapping tab B while A is selected cross-fades/morphs both pills
  simultaneously.
- **Label:** shown **only on the selected item**, and only if it fits:
  `labeled = !item.iconOnly && (count × 51 + 6 + 9 + clamp(labelWidth, 0,
  92)) ≤ availableWidth`. Label: 9 dp gap after icon, font **14**, weight
  **800**, GoogleSansFlex (`wdth 115 / opsz 32 / ROND 60`), `onPrimary`/
  `onSurface` tint, max width **92**, ellipsis, single line.
- **Motion:** all 450 ms (`Express.normal`) — container colour/padding and
  icon scale use `Express.bouncy`, a `SpringSimulation` with
  `stiffness 380, dampingRatio 0.55` sampled over 0.55 s (under-damped,
  slight overshoot); the label's `AnimatedSize` uses the same 450 ms with
  curve `Cubic(0.20, 0, 0, 1)` (Material "emphasized").
- **Press feedback:** none (plain `GestureDetector.onTap`; no scale, no
  ripple).
- **Slide-to-select:** **not implemented** — tap only, no long-press drag.
- **Haptics:** none.
- **Compact-on-scroll:** none — the Express bar does not fold.

### Minimal (`appStyle = 1`)

- **No bottom navigation bar exists.** On phone-width layouts the shell
  renders only `HomePage` (a single scrolling page); there is nothing to
  float. `MinimalNavRail` exists but is a **side rail** used only in wide
  layouts (208 dp / 76 dp compact), styled as full-ink selected rows — out
  of scope for the bottom bar.

### Wide layouts (all styles)

At ≥ 640 dp (Android) the bottom bar is replaced by a left **side rail**:
Classic `_NavRail` (212/76 dp, radius-14 rows, selected = `primary @ 0.14`
wash), Express `ExpressNavRail` (224/80 dp, brand header, cookie/squircle
icon chips), Minimal `MinimalNavRail` (208/76 dp, selected = solid
`onSurface` pill with `surface` text). Rail items have hover states
(desktop) and 260 ms `easeOutCubic` colour transitions; details are in the
source files if ever needed.

---

## Compose mapping (guidance only)

Suggested equivalents — adapt, don't copy:

- **Shell:** `Box`/`Scaffold` with content `Modifier.padding(bottom =
  navHeight + bottomInset + gap)` or rely on each screen's own bottom
  padding (current design scrolls content under the bar); place the bar in
  `Box(Modifier.align(Alignment.BottomCenter).padding(bottom =
  WindowInsets.navigationBars.asPaddingValues()… + 12.dp))`.
- **Classic bar chrome:** `Surface`/`Box` with `clip(RoundedCornerShape(
  percent = 50))`, `background(brush/scrim)` + `BlurEffect`-style backdrop
  (Compose has no direct `BackdropFilter`; options: `RenderEffect` on an
  AndroidView, or a translucent scrim + the EdgeBlur gradient equivalent —
  `Brush.verticalGradient` with the alpha stops listed in §1). Shadows:
  `Modifier.shadow(elevation, shape)` approximates, or layered
  `BoxShadow` via `Modifier.drawBehind`.
- **Lens:** a `Box` behind a `Row` of equal-weight cells. Drive position
  with `Animatable<Float>` in tab-index units; on release
  `animate(Animatable → Spring)` using `spring(dampingRatio ≈ 0.73,
  stiffness ≈ 420)` — Compose's `Spring` takes dampingRatio/stiffness
  directly (`dampingRatio = 2·ζ·√k` relation: Flutter damping 30 @ mass 1,
  stiffness 420 ≈ `dampingRatio ≈ 0.73, stiffness ≈ 420` mapped to Compose's
  `spring()`; verify feel on device). During drag, set the `Animatable`
  value directly from `pointerInput` `awaitEachGesture`/`detectDragGestures`
  or `detectTapGestures` + `awaitLongPressOrCancellation` then
  `drag`. Lens width/height from the same formulas in §3 — compute in
  `Modifier.layout` or `graphicsLayer`/`offset`.
- **Per-item tint:** `lerp(muted, primary, near)` where
  `near = 1 − |lensPos − i|` — recompute on each lens frame via
  `derivedStateOf`/snapshot state read in composition.
- **Press state:** `InteractionSource` + `collectIsPressedAsState`, or a
  plain `MutableState` toggled in `pointerInput` for the long-press-only
  press effect (220 ms `tween(220, easing = FastOutSlowInEasing)`-ish —
  Flutter `easeOut` ≈ `CubicBezierEasing(0,0,0.58,1)`-family; use
  `EaseOut`).
- **Compact-on-scroll:** hoist a `MutableState<Boolean>` fed by the
  content's `NestedScrollConnection`/`onScroll` delta (>4 / <−4 thresholds,
  reset near top), animate height 64↔50 with `animateDpAsState(tween(320,
  easing = FastOutSlowInEasing))` (Flutter `easeInOutCubic` ≈
  `CubicBezierEasing(0.42, 0, 0.58, 1)`).
- **Express bar:** per-item `AnimatedContent`/`animateColorAsState` +
  `animateDpAsState` for padding and `animateFloatAsState` for icon scale;
  label via `AnimatedVisibility(expandHorizontally)` or
  `animateContentSize`; spring `spring(dampingRatio ≈ 0.55…(from
  dampingRatio param), stiffness ≈ 380)` sampled feel over ~550 ms.
- **Haptics:** `LocalHapticFeedback.current.performHapticFeedback(
  HapticFeedbackType.LongPress)` on long-press start and
  `TextHandleMove`/`SegmentFrequentTick` per tab boundary if you choose to
  add ticks — current app is silent.
- **Reduce motion:** read `Settings.Global.ANIMATOR_DURATION_SCALE` or
  `LocalInspectionMode`-style checks; current bars ignore it, so optional.

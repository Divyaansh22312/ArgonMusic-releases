# ArgonMusic Theme System Design Reference

This document records original design architecture notes for ArgonMusic's expanded theme engine, created for `PATCH_FIXES_2.md` Part 3.

> [!IMPORTANT]
> **AGPL-3.0 Compliance Note**: Nuclear (`nuclearplayer.com`) is licensed under AGPL-3.0. In accordance with `PATCH_FIXES_2.md`, **zero** CSS files, TypeScript/JSON source files, color hex tables, images, or assets from Nuclear were copied into ArgonMusic. Every ArgonMusic palette, shader, procedural painter, JSON schema, and animation is authored from scratch in ArgonMusic's own `ArgonThemeData` token system using Nuclear's public site/documentation strictly as mood and structural inspiration.
>
> **REA Tooling Note**: `inspect_web_page` / `list_browser_targets` in REA require a running Chromium CDP session on this host (not attached during this build step); public documentation summaries from `nuclearplayer.com` and public release pages were studied directly instead.

---

## 1. Architectural Lessons Adopted (Conceptual Design Only)

1. **Paired Surface & Foreground Token Roles**:
   - Rather than assigning isolated text colors that break legibility across themes, every structural container pairs a background surface token with verified foreground text tokens:
     - Base canvas: `background` / `backgroundSecondary` ↔ `textPrimary`, `textSecondary`, `textMuted`
     - Elevated cards & popovers: `surfaceCard` / `surfaceElevated` / `surfaceSolid` ↔ `textPrimary`, `textSecondary`
     - Interactive controls: `accent` / `playButtonBackground` ↔ `playButtonForeground` (WCAG AA checked automatically)
     - Navigation & pills: `navSelectedBackground` / `navSelectedBorder` / `navSelectedIcon` / `navSelectedText`, `badgeBackground` / `badgeBorder` / `badgeText`
     - Glass surfaces: `glassBaseFill`, `specularHighlight`, `borderLight`, `borderSubtle`, `glassShadowColor`

2. **Optional Layered Atmospheric Backdrop**:
   - A theme consists of **(a)** the token set plus **(b)** an optional, lightweight procedural background layer (fragment shader or cached `CustomPainter`), never per-particle widgets and never live full-list blurs.
   - All atmospheric layers respect accessibility & power flags (`reduceMotion`, `batterySaverMode`, `highPerformanceMode`, `reduceTransparency`) and pause when the window is hidden or the app is backgrounded.

3. **Organized Theme Picker + Live Previews + Custom Theme JSON**:
   - Themes are grouped logically into **Dark**, **Light**, **Seasonal**, and **Artistic** categories.
   - Each card renders a live miniature preview swatch (background + surface + gradient accent + subtle animated/static motif preview) so users immediately see the mood before switching.
   - Users can star **favorite themes**, enable **Auto by time of day** (sunlit daytime light palette transitioning automatically to night palette after dusk), and open a **Custom Theme Editor** with live WCAG AA checks and JSON import/export in ArgonMusic's own schema (`ArgonCustomThemeDefinition`).

---

## 2. Original ArgonMusic Palette & Motif Direction

| Theme Name | Modes | Mood & Palette Direction | Atmospheric / Pattern Motif |
|---|---|---|---|
| **Default** | Dark & Light | ArgonMusic's flagship neutral charcoal/ice-white, dark gold, obsidian/ivory palettes | Soft ambient corner blooms responding subtly to current track tones |
| **Aurora** | Dark & Light | Midnight indigo-slate (`#060A14`–`#0B1224`) with aurora teal, emerald mist, violet & magenta ribbon highlights; Light variant uses airy ice-teal & pale seafoam | **Dark**: Reduced-resolution cached GLSL fragment shader aurora curtains + subtle twinkling stars + iridescent glass edges + beat brightness pulse. **Light**: Soft cool-mint zenith wash & delicate ribbon shimmer |
| **Ember** | Dark & Light | Dark obsidian coal with glowing amber, vermilion & warm copper; Light pairs parchment cream with toasted terracotta & amber | Warm hearth radial ember gradient and subtle rising ash/ember motes |
| **Lagoon** | Dark & Light | Deep abyssal navy-teal with turquoise & bioluminescent aqua; Light pairs clear sky-mist white with coastal teal & cerulean | Slow layered underwater caustic light wash |
| **Arctic Moss** | Dark & Light | Cool basalt slate with muted lichen & sage-moss greens; Light pairs frosted mist grey with botanical sage | Calm northern tundra wash with soft cool mist arcs |
| **Argon Festive (Christmas)** | Seasonal Dark | Deep winter evergreen/burgundy hearth, crimson berries & crisp snow-white highlights | **Single-layer 3-depth pooled particle painter** drawn cleanly above background and below foreground chrome (configurable intensity: Off / Light / Medium / Heavy, Player-only toggle, frame-time adaptive count) |
| **Royal Aurum** | Artistic Dark | Deep wine velvet & spun champagne gold | Velvet ambient drape + optional champagne dust particles |
| **Obsidian Bloom** | Artistic Dark | Deep forest night & emerald bioluminescence | Soft botanical corner silhouettes |
| **Black & Purple** | Artistic Dark | Pitch obsidian & vivid royal violet | Radial violet aura |
| **Nebula** | Artistic Dark | Deep cosmic indigo-black with soft magenta-violet & cerulean gas clouds | Layered cosmic cloud gradient + deterministic crisp pinpoint starfield |
| **Riso** | Artistic Light + **Riso Night** | Bright cotton-paper cream (`Light`) or ink-slate (`Riso Night`) paired with vivid flat print-ink cyan, magenta & sunflower yellow anchors | Procedural risograph micro-halftone dot texture + subtle print-plate offset shadow accents |
| **Seigaiha** | Artistic Light & Dark | Deep indigo ink (`Dark`) or washed rice-paper (`Light`) paired with seafoam & slate-blue accents | Procedural concentric *Seigaiha* scalloped wave arcs with ultra-gentle shimmer |
| **Chesterfield** | Artistic Dark | Rich oxblood mahogany & aged saddle leather paired with brushed brass accents | Procedural diamond-tufted geometric stitching pattern + brass specular highlights |

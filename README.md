# Globus IMP Simulator — Vostok 1

A native macOS app (Objective-C, AppKit + SceneKit) that simulates the Soviet
**Globus IMP** navigation instrument flown on Vostok 1 — the electromechanical
analog computer that showed Yuri Gagarin where he was over the Earth on
12 April 1961 — together with a 3D Vostok 1 spacecraft orbiting a real-time
Earth.

![Vostok](preview.png)

## Build

Requires macOS 13+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
xcodebuild -project GlobusIMPSimulator.xcodeproj -scheme GlobusIMPSimulator build test
# or just open the project in Xcode and hit Cmd+R
open GlobusIMPSimulator.xcodeproj
```

## Features

- **Globus 2D** — a faithful front-face rendering of the instrument drawn with
  CoreGraphics: the rotating terrestrial globe under the fixed red crosshair
  (the spacecraft's nadir point), «ШИРОТА»/«ДОЛГОТА» drum counters, the
  larger «ЧИСЛО ВИТКОВ» orbit-counter drum (2 white digits + 1 red fraction
  digit). It reads `00.0` at launch, stays there before orbital insertion and
  counts completed revolutions afterwards,
  day/night terminator shading, the green printed Vostok 1 route under the
  crosshair, and **working Э / О calibration knobs**. The Э knob offsets the
  dead-reckoning longitude; the О knob advances or retards the mechanical
  position along the orbit, turning the printed route beneath the crosshair.
  Both are full-turn trims with their own readouts and detents: drag a knob to
  turn it, or click it without dragging to return that trim to zero. The
  period, node and starting angle (T / λ / α) stay in Configuration, where
  they belong. The two knobs, tick rings, labels and readouts fit inside the
  recessed panel seam. Scroll the mouse wheel
  over the instrument to zoom the
  globe; the default-style Reset view button at the top right restores zoom and
  center. The retired E/LS rocker and
  green landing-site lamp are gone; engine landing mode still works from the
  playback controls.
- **3D Globus inset** — the SceneKit instrument (aluminum housing, rotating
  globe, crosshair dome, green route print, dial counters and knobs) is a
  resizable picture-in-picture child of the 2D faceplate.
  The globe turns beneath the fixed crosshair as Gagarin saw it, with the
  route line attached to the globe mesh. Its default camera is a front-on
  orthographic view, so the green trace projects to exactly the same place as
  on the flat 2D faceplate while both views print the identical measured route
  samples on the globe surface. Reset view restores
  that framing after orbiting. A single high-contrast Reset view
  button sits at the top right as a momentary push button, legible over the
  dark scene. No X-ray mode or internal mechanism view remains.
  A persistent `3D` toolbar button restores the inset
  after closing; it hides and pauses automatically on other tabs so it can
  never float over the Earth view.
- **Vostok & Earth 3D** — NASA-derived day/night/cloud/normal/specular maps on
  a GMST-rotating Earth, real subsolar lighting with a day/night terminator,
  atmospheric rim and star field. The two-module Vostok 3KA model includes the
  2.3 m descent sphere («шарик»), heat shield, gold-foil instrument cone, TDU
  retrorocket, cold-gas jets, Vzor sight, ejection hatch, umbilicals and whip
  antennas. Follow / Nadir / Overview are a three-segment camera tab at the
  top-left, with a single high-contrast Reset view momentary button at the
  top-right styled like the camera tab. The tab has a white border, white
  labels on black and a white segment with black text when selected; scroll the
  mouse wheel or pinch over the scene to zoom and drag to orbit the camera.
  Wheel and pinch zoom work immediately in every mode without clicking first.
  Each mode keeps its own zoom and orbit, and Reset view restores only the
  active mode to its own default zoom and framing. Retrofire
  lights the TDU flame, and the separation failure tumbles the craft. The green
  ground-track line is the only route visual: it is built from the same bundled
  route samples as the 2D and 3D globes, fixed in the Earth-fixed frame so it
  no longer flickers, and the old orange inertial orbit line is gone.
- **Gagarin route auto-travel** — the `Gagarin route` button resets to launch,
  opens the Earth view and flies the complete Vostok 1 timeline in ~26 s,
  switching chase → overview → nadir camera phases while the scrubber keeps
  climbing from the Baikonur launch zone into orbit, following the historical
  arc and descending to the landing site near Saratov without cutting through
  the Earth. Manual play,
  scrubbing or speed takes control back; stale mission
  events no longer overwrite the route/completion status. Ordinary playback
  stops at the end of the route, and pressing Play always restarts a route from
  MET 00:00:00 with the scrubber back at zero, returning the 2D Globus and 3D
  Vostok to the Baikonur launch site.
- **Vostok 1 preset** — the historical mission timeline from the bundled
  GeoJSON resources (launch 06:07 UTC, insertion 06:18, retrofire 07:25 over
  Angola, ejection 07:54 and landing 07:55 near Saratov) with real-time or
  accelerated playback (1×…600×).
- **Configuration aside** — an opaque popup panel that slides out from behind
  the window's trailing edge and overlays the right side without resizing the
  instrument or 3D view. Its inspector scrolls only when the content needs it,
  and the panel stays below the toolbar controls so no button is covered. A
  visible close button and the toolbar toggle both hide it again; its title and
  subtitle are left-aligned in EN and РУ. Opening it shifts the 3D inset and the
  2D Reset view button left so their top-right controls stay visible, and the
  Earth 3D camera modes are segmented tabs with a contextual high-contrast
  Reset view button that matches the tab and remains readable against the black
  scene. The 1 Hz solenoid option quantizes every mechanical Globus readout
  while the 3D spacecraft stays on the smooth flown route.
- **Missions tab** — full-height route and event tables. Actions are grouped
  into two aligned rows (Load / Save As / Import, then Export / Delete) under
  the route list, so saved routes and event timelines use the whole tab.
  Deleting a saved route highlights the row above it instead of clearing the
  selection. Automated test-route artifacts are hidden from the sidebar while
  user-authored routes remain available.
- **Readable controls** — the bottom playback bar and its buttons, checkboxes,
  scrubber and clock label use AppKit's system default colors and bezel styling,
  so they follow the active appearance automatically. The flight status label
  keeps its warning-amber highlight. Buttons stay centered and share a 32 pt
  height; the stacked Missions actions use the same defaults. The styling
  survives play, route and EN / РУ language changes.
- **Radio communications window** — Help > Radio Communications… (⇧⌘R) opens
  a separate resizable window with the complete Vostok-1 air-to-ground record,
  paired with the 1991 Izvestiya TsK KPSS transcript and grouped into the four
  Spacelog phases: Preparation, Launch, Earth orbit, and Reentry and landing.
  All 214 entries show the speaker's full name and callsign or ground station,
  portrait, Moscow mission time, VHF/HF channel, the Russian original and the
  English translation; three notes close the record with the 10:35 re-entry,
  10:55 ejection and 11:05 landing. The bundled 82-second pre-flight recording
  from Roscosmos (public domain) plays in the window with seek and time
  controls. Switching EN / РУ relabels the phases, speaker roles and window
  chrome without losing the transcript.
- **Identified voices** — Yuri Gagarin (“Kedr”); Sergei Korolev, Nikolai
  Kamanin, Pavel Popovich, Konstantin Rudnev and Mark Gallay (“Zarya-1”);
  Yu. S. Bykov (“Zarya-1” bunker); Seleznev and Titarev (“Zarya-2”,
  Kolpashevo); Karpenko (“Zarya-3”, Yelizovo); Kadushkin (“Vesna”,
  Khabarovsk) and Khoroshilov (“Vesna”, Moscow).
- **In-app Help** — the Help menu opens a scrollable bilingual window with a
  quick start, a view guide covering per-mode wheel/pinch zoom and Reset
  controls, step-by-step configuration instructions, radio-window notes and
  tips. The Russian help is localized in full.
- **Standard application menu** — the app menu provides About (the system
  About panel with version and credits), Services, Hide / Hide Others / Show
  All and Quit, alongside the View and Help menus.
- **Bilingual UI** — switch EN / РУ at runtime from the toolbar or View menu.
  All interface strings live in `Resources/en.lproj/Localizable.strings` and
  `Resources/ru.lproj/Localizable.strings`, loaded explicitly so the choice
  follows the in-app switch rather than the system language.
- **Configurable globus** — inclination (the globe axis angle), orbital
  period (nominal 91.85 min ±5, exactly like the real cone-cam correction),
  λ0, landing angle, terminator mode, built-in map style (Soviet duotone /
  Blue Marble), graticule, shading, and 1 Hz solenoid stepping. **Match 3D
  Globus view** (on by default) orients the 2D map and printed route exactly
  like the 3D inset; turn it off to keep the legacy 2D map orientation.
- **Save / Load / Delete** — custom routes (`.globusroute`) and globus configurations
  (`.globusconfig`) as JSON under
  `~/Library/Application Support/GlobusIMPSimulator/`. Missions supports route
  import/export. In the configuration aside, Save Configuration… prompts for a
  name, confirms the saved name and adds an entry to the Load list; Load
  Configuration… restores a saved entry or opens a `.globusconfig` / `.json`
  file from disk, and Delete Configuration… removes a saved entry after
  confirmation. Reset to Vostok 1 restores the historical settings and live
  readout values (MET 00:00:00, revolution `00.0`).
- **Sample polar route** — `Resources/South-Pole-to-North-Pole-2-Turns.globusroute`
  is a 180-minute route from 90° S to 90° N while making two full 360° turns
  around Earth. Missions > Import loads the file from disk; the same JSON in
  the route library appears in the route list and can be opened with Load.
  Both the 2D faceplate and the 3D inset print the same 361 sampled points.

## The authentic math

The instrument's own circular-track model remains available for custom routes,
the Configuration T / λ / α controls and the faceplate Э / О trims:

```
lat = asin(sin i · sin(2πt/T))
lon = atan2(cos i · sin θ, cos θ) + Ω⊕ · t + λ0
```

The Э trim adds directly to the displayed longitude. The О trim shifts the
mechanical sample time by trim/360 of an orbital period, so it moves both the
globe position and the revolution-counter fraction without touching the 3D
spacecraft state.

The Vostok 1 preset, however, follows the bundled measured route in
`Resources/route.json` (named events), `Resources/route-interpolated.json`
(one-minute ground track) and `Resources/globus.json` (unwrapped longitude and
altitude). One `OMRouteTrack` feeds the 2D faceplate, the 3D inset and the Earth
scene, so the printed line and the spacecraft never disagree. All three views
print the route on the globe surface rather than at the flown altitude; the
same small radial lift keeps the line clear of the sphere without z-fighting.
The Earth ground track therefore hugs the map and is occluded by the Earth
below the limb, exactly like the Globus route. Saved routes without
ground-track samples fall back to the circular fit; spacecraft position can
still use the two-body Kepler solution (169 × 327 km, i = 64.95°) with blended
ascent/re-entry legs.

## Sources

- Ken Shirriff, [*Inside the Globus INK: a mechanical navigation computer for Soviet spaceflight*](https://www.righto.com/2023/01/inside-globus-ink-mechanical-navigation.html)
- [Globus IMP — Wikipedia (es)](https://es.wikipedia.org/wiki/Globus_IMP)
- Slava Gerovitch, [*Computing in the Soviet Space Program*](https://web.mit.edu/slava/space/introduction.htm)
- [Vostok 1 — Wikipedia](https://en.wikipedia.org/wiki/Vostok_1), [ESA: The flight of Vostok 1](https://www.esa.int/About_Us/50_years_of_ESA/50_years_of_humans_in_space/The_flight_of_Vostok_1)
- [Yuri Gagarin Radio Communications](https://www.youtube.com/watch?v=Lr60VlOAlZE) (Technic Recordings) — English subtitles and speaker portraits
- [Spacelog: Vostok 1 transcripts](https://vostok1.spacelog.org/) — Preparation, Launch, Earth orbit, and Reentry and landing phase transcripts
- [Spacelog: Vostok 1 people](https://web.archive.org/web/20260117140113/https://vostok1.spacelog.org/people/) — Gagarin, Kamanin and Korolyov biographies
- [Radio communications between Yuri Gagarin, Sergei Korolev and Ground Control](https://archive.org/details/RadioCommunicationsBetweenYuriGagarinSergeiKorolevAndGroundControl) — Roscosmos pre-flight recording, Public Domain Mark 1.0
- [First Orbit](https://www.newphilosopher.com/videos/first-orbit/) — documentary using Gagarin's archive mission audio
- [«Известия ЦК КПСС», 1991, Nº5](https://fantlab.org/edition310671) — Russian transcript of the Vostok-1 radio recording
- [Gunter's Space Page — Vostok-3K](https://space.skyrocket.de/doc_sdat/vostok-3k.htm) (spacecraft modules, TDU and RCS details)
- [Записи переговоров между Ю. Гагариным и пунктами управления полетами](http://www.coldwar.ru/arms_race/iniciativa/zapisi-peregovorov-s-gagarinom.php)

## Credits & licenses

- Earth day texture: NASA Blue Marble (public domain).
- Radio recording: Roscosmos, [archive.org](https://archive.org/details/RadioCommunicationsBetweenYuriGagarinSergeiKorolevAndGroundControl), Public Domain Mark 1.0.
- Night lights, clouds, normal and specular maps: NASA-derived textures distributed with the three.js examples; procedural fallbacks are included for bare checkouts.
- Globus IMP photos referenced from Wikimedia Commons (CC BY-SA 3.0, François Guay).

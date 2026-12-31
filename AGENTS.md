# AGENTS.md: householder

A norns script with a custom SuperCollider engine: a **bucket brigade reverb**, after the signal
flow of the Fairfield Circuitry _Placeholder_ pedal. It's a three-line feedback delay network whose
matrix cancels each line's feedback to itself (Householder style), doubled for stereo. The screen
is an animated perspective "room". The same folder is also an fx mod effect.

The name is deliberately not "Placeholder": it's an homage, not the product. Keep Fairfield's name
only in the README credit. This is the sibling of `../shallows` (same structure, same conventions);
when in doubt, do what shallows does.

## Status (2026-12-31)

- v1.2.0. The user runs a norns shield (stable firmware) with vehka/fx (the rack). They tried v1.0.0
  on it and it "sounds great". It sang a high-pitched screech above DECAY 84% at very short sizes, which
  v1.1.0 fixes (lesson 5). v1.1.0 also makes RATIO, DECAY and TONE show on the screen. Neither change
  has been heard or seen on the device yet. v1.2.0 makes stereo rooms sing from DECAY 85% and widens NOISE
  (lesson 6); not heard on the device yet either.
- Verified offline: the engine compiles, NRT renders pass `check_renders.py`, the Lua harness
  passes, the fx mod harnesses pass (fork, original, rack), and the screen previews render cleanly.
- **CPU on the Pi (2026-12-18, measured):** about 20 points of scsynth's budget (scsynth `/status`
  average CPU) in the vehka rack. On rachim (57% alone) that took the peaks over 100%: jack xruns,
  heard as pops. Harold is about 11. Offline, at the same settings: harold 1, householder 1.85,
  temper about 3.2, wilco 1, shallows and longevity 0.7.
  Where it goes: the six `PinkNoise` (hiss) are 24% of it, then the `DelayC` lines, LPFs and tanh.
  Bit-identical savings applied (nulled against the old renders, about 7%): the screen-only
  followers at control rate (`Amplitude.kr(A2K.kr(x))`), the lines' cutoff at control rate (LPF
  reads it once per block), no dry term when mix is the constant 1. **Rejected by ear:** one hiss
  source per side instead of per line (11% cheaper, but the singing came out darker). Keep one
  `PinkNoise` per line.
  Also unknown: whether the ranges feel right by ear.
- Possible next steps, to do only if asked: tune DECAY/TONE/SIZE curves from the user's listening
  notes; crow inputs for the pedal's D (decay CV) and S (size CV, "flips delay lengths") jacks; an
  INSERT (fx loop on the main feedback path) via the fx mod; grid/arc.

## Files

```
householder.lua              entry: UI, enc/key, polls, animation clock, cleanup
lib/householder_engine.lua   params (specs, formatters, actions → engine commands), panel/switch tables,
                             delays() (Lua copy of the line lengths), monitor helpers
lib/Engine_Householder.sc    Engine_Householder : CroneEngine; *room (the shared DSP); *delays; SynthDef
                             \householder_room; commands + polls
lib/FxHouseholder.sc         the room as an fx mod effect (SynthDef \fxHouseholder), duck-typed: see "fx mod effect"
lib/mod.lua                  the fx mod effect's Lua side: the "fx householder" param group in every script
lib/mod_menu.lua             SYSTEM > MODS > HOUSEHOLDER page for the effect (static panel)
README.md                    user docs (controls, params, install)
test/run_tests.sh            offline test suite (see Testing)
```

Install on the device: copy the folder to `dust/code/householder/`. **SYSTEM > RESTART** is needed only
when a `.sc` file changes; Lua-only changes need just a script reload.

## Source of truth for the design

The pedal's spec sheet: <https://cdn.shopify.com/s/files/1/0234/8231/files/EB_Specifications.pdf>
(`pdftotext -layout`; page 3 is the block diagram, so render it with `pdftoppm` to read it).
The diagram: three parallel BBD lines, each with its own feedback VCA (out of phase), plus a
fourth path where the sum of the three outputs goes through the TONE tilt and is fed back to all
three (in phase). All four VCAs share one gain (DECAY). Net effect: each line is fed only by the
other two, a g·(J − I) matrix, but the tilt sits only on the shared path, so the cancellation is
never exact. The wet output is the tilt output → HI CUT → MIX. The mapping:

| Pedal                                                                       | Here                                                                                                                         |
| --------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| Three BBDs (V3205, 4096 stages), clocked by a microcontroller              | `DelayC` (max 0.35 s) between a 13 kHz anti-alias LPF and a recovery LPF tracking the clock: `(1024 / dt) · 0.7`, clipped 2–13 kHz |
| SIZE: reference delay; RATIO scales lines 2/3 (equal at noon)               | `*delays`: `r = 2^((ratio − 0.5)·3)`; lines = `[size, size·r^0.618, size·r]`, clipped 1.5–300 ms. **Lua mirrors this in `Householder.delays`** (screen): keep in step |
| Feedback: own path −g, shared path +g·tilt(sum)                             | `x_i = in + g·(shared − y_i)`, via `LocalIn`/`LocalOut`; each line is delayed `dt − ControlDur` so the loop time is the line's length |
| DECAY: single reflection → self-oscillation, onset at 2–3 o'clock           | `g = IEnvGen` curve 0 / .2 / .4 / .45 / .48 / .5 / .575 / .65 at knob 0 / .25 / .5 / .65 / .75 / .8 / .85 / 1 (lesson 6). The common-mode loop gain is 2g, so g = 0.5 (knob 0.8) is the edge |
| Self-oscillation sings notes; overridden by strong input                    | `(x·0.7).tanh / 0.7` at each line input (BBD headroom): the loop saturates, and a loud input compresses it. A one-pole **damp** on the shared path closes from 16 kHz (knob ≤ 0.7) to 4.5 kHz (0.8) and 2.5 kHz (1), so the singing lands on a low harmonic (lesson 5) |
| TONE: tilt around 500 Hz, in the wet and main feedback paths                | `OnePole` LP at 500 Hz + (x − LP) HP. Flat at noon; each end **cuts** the far side by up to 4.5 dB and **never boosts** (see lesson 1). The wet gets makeup gain `2^(|tilt|·0.375)` |
| MOD DEPTH none/slight/more; TYPE cyclical/both/random; each line its own   | relative depth 0 / 0.6% / 2.5% of each line; `SinOsc.kr` and `LFNoise2.kr` per line at distinct rates; weights 1/0, .7/.7, 0/1 |
| HI CUT toggle: open 8k / slight 4k / more 2k, first order                   | `OnePole` on the wet output only                                                                                             |
| No companding: noisy                                                        | `PinkNoise` inside each line (in the loop, so it builds with DECAY); `noise` param: n²·0.004 up to the default 0.2, then steeper, +25 dB at 1 (lesson 6)                                           |
| PAD jumper                                                                  | "input stage" option: −6 / 0 / +6 dB into a `tanh` soft clip                                                                 |
| MIX, VOLUME (unity at noon, plenty of output)                               | equal-power cos/sin crossfade; volume in dB on the Lua side, linear amp on the engine                                        |
| (extra) stereo                                                              | **Two networks**, A (L) and B (R). B's lines are `width · max(30%, 3 ms)` longer (see lesson 5), with their own modulators. The shared paths cross-feed 25% (`shared_A = 0.75·tilt(ΣA) + 0.25·tilt(ΣB)`), so one side blooms into the other; the cross-feed fades to 0 from DECAY 0.8 to 0.85 (lesson 6). `field` (option order is PSET-stable, append only): 0 mono = L+R in, output folded to mono, no width or cross-feed; 1 stereo (default); 2 mono > stereo = L+R into both rooms |
| (extra)                                                                     | wet soft ceiling `(wet·0.4).tanh`: linear at playing levels, keeps singing under full scale (peak ≈ 0.9)                     |
| (extra)                                                                     | `bypass` (20 ms lag): the input stops feeding the room and the dry passes. `trails` 1 lets the tail ring on (and singing keeps singing); 0 mutes the wet too |
| (extra)                                                                     | fx mod sends `send_a`/`send_b` exactly as shallows: `~sendA`/`~sendB` read once in `alloc`, an owned silent `sinkBus` if nil |
| CV D (decay), CV S (size, "flips delay lengths"), INSERT loop               | not implemented (norns has no CV in; see next steps)                                                                         |

Engine polls (Lua polls them at 30 Hz): `hh_line1..3` (each line's level, the mean of the L and R rooms),
`hh_wet` (wet output level).

## fx mod effect

The same as shallows' (read `../shallows/AGENTS.md`, "fx mod effect", for the reasoning). The differences:

- `Engine_Householder.room(rawL, rawR, mix, bypass, trails, ctl)` is the shared DSP;
  `\fxHouseholder` passes `1, 0, 1`. Change the sound there, once.
- **One `LocalIn` per SynthDef.** `room` uses `LocalIn`/`LocalOut`, so it can appear only once in a def.
  The rack builds one def per unit, so it's fine; never call `room` twice in one SynthDef.
- OSC: `/fx_householder/slot`, `/fx_householder/set`. Engine-unit values: volume linear, size in s,
  hicut in Hz, input in dB, depth/modtype/field as 0-based ints. There are no triggers.
- Param IDs (stable): `fx_householder` (group, 14), `fx_householder_slot`, `_slot_drywet`, `_size`,
  `_ratio`, `_decay`, `_tone`, `_volume`, `_depth`, `_modtype`, `_hicut`, `_input`, `_noise`, `_field`, `_width`.
- **vehka/fx rack:** `FxUnit.register(\householder, ..., (title: "householder", tail: 8))`. The rack
  sends raw values, so the unit keys are `size_ms`, `volume_db`, and option indexes (1-based)
  `depth_i`, `modtype_i`, `hicut_i`, `input_i`, `field_i`, under the v1 param IDs (`param_id`).
  `rackField` converts them.
- **SYSTEM > MODS page:** E2 picks from SLOT, SIZE, RATIO, DECAY, TONE, MIX, VOLUME, MOD DEPTH, MOD TYPE
  and HI CUT. E3 changes, K2 goes back, and K3 does nothing. A still room (it redraws only on input, no
  polls) drawn like the script's: walls from `HH.delays` with the RATIO fan (FAN 40), TONE surfaces
  (seams, or a fixed LCG cork stipple), DECAY as 0..5 static echo frames, walls doubled when it sings.
  Previews `menu_tile`, `menu_cork`. Keep it in step with the script's screen.

## Params (stable IDs: keep them for PSET/PMAP compatibility)

Panel: `householder_size` (ms), `householder_ratio`, `householder_decay`, `householder_tone`,
`householder_mix`, `householder_volume`, `householder_depth`, `householder_modtype`, `householder_hicut`.
INSIDE: `householder_input`, `householder_noise`, `householder_field`, `householder_width`,
`householder_trails`, `householder_monitor`, `householder_bypass`.
FX SENDS (only if `require('core/mods').is_loaded('fx')`): `householder_send_a`, `householder_send_b`.
Separators: `householder_panel`, `householder_inside`, `householder_fx`.
Option orders are PSET-stable (append only): depth none/slight/more, modtype cyclical/both/random,
hicut open/slight/more, input pad/normal/boost, field mono/stereo/mono > stereo, trails off/on.
Startup policy: the same session autosave as shallows (`norns.state.data .. 'session.pset'`, written in
`cleanup()` after a complete init, read silently in `init()`, bypass forced off, then one `params:bang()`).
`lib/session.lua` saves and restores only the script's own params (those `add_params` adds), never the system's in the
same paramset, which `params:write` would include (reverb, compressor, softcut inputs). The same file is in harold,
householder, longevity, shallows, wilco, pollen and terrarium.

## UI

- E1 pages through the pairs (SIZE·RATIO / DECAY·TONE / MIX·VOLUME); E2/E3 edit the lit pair.
  The values show for 2.5 s after a turn or page change, over a black box at the top left; the
  rest of the time the room is unobstructed.
- K3 toggles bypass ("out of it"), as in harold, longevity, shallows and wilco (the user wants K3 = bypass
  across the scripts). Hold K2: E1/E2/E3 set mod depth / mod type / hi cut, with an overlay.
- Screen: a one-point perspective room (vanishing point 64,24; floor edge y 50; plane at depth p is
  scaled by 1 / (1 + 9p)). Depth p of a line = log(d / 1.5 ms) / log(300 / 1.5). One wall per line,
  sorted far to near, lit by `glow` (the line poll, instant rise, fall ×0.80..0.97 per frame with DECAY);
  the walls sway by mod depth/type (Lua-side, not polled). Every panel knob shows (the user asked for
  RATIO, DECAY and TONE to read on screen):
  - RATIO: walls 2/3 also slide sideways by (p_i − p_1)·50 px, left and right: noon is one stacked wall,
    off noon a staggered fan. Room edges run from the screen corners to the farthest wall (with its slide).
  - DECAY: wavefronts are a ring of wet levels; front n shows the **rise** of the level n·3 frames ago, so
    a hit is one bright frame travelling and a steady tail draws nothing. They bounce between the
    listener and the farthest wall for 1..5 crossings (DECAY 0..0.8), ×(0.35..0.85) per crossing. Above
    0.8 the walls hum (±1–2 px jitter, by how hard it sings and the wall's glow).
  - TONE: the surfaces. Above 0.55, perspective tile seams on floor and ceiling (2..6); below 0.45, cork
    stipple (up to 90 dots, spread evenly on screen) on floor, ceiling and side walls; the back wall
    keeps its grid/stipple (0.6/0.4). Wavefront brightness ×(24 + 18·tone).
  A chair at the front (the listener). Three toggle glyphs at the top right, positioned like the pedal's
  levers. Knob strip as in shallows.
  User-rejected designs: none yet. (A first version drew every wavefront at its level; it read as a
  static tunnel, so it was replaced with the rise-only fronts before the user saw it.)
- Rendering: a `clock.run` loop at 30 fps calls `tick()` and then the global `redraw()`.

## Lessons learned (don't regress these)

1. **No gain above unity in the loop.** The first TONE was a symmetric ±6 dB tilt (then ±3.6, then
   +1.5/−6). Any boost on the shared path pushed the room into singing at moderate DECAY (0.6), because the
   lows barely lose energy in the loop. TONE now only cuts, with makeup on the wet. `check_renders.py`
   checks that both tone extremes still decay at DECAY 0.6.
2. **Stereo needs two networks.** With RATIO at noon all three lines are identical, so spreading the lines
   across L/R gave correlation 0.99. Two rooms with offset lengths and independent modulation give
   −0.4..0.5. Mono field sets width and cross-feed to 0 and folds the output.
3. Everything from shallows applies: the system input monitor (mute it with `audio.level_monitor(0)` from
   the param action, restore it in `cleanup()`); start the pen on a circle before `screen.circle`; never
   ship a `.sc` stub here (the test stub is `.sc.stub`); never name an optional class in a `.sc`
   (`\FxUnit.asClass`, `\FxSetup.asClass`); no engine commands from `cleanup()`.
4. **Test shell:** the user's interactive shell is zsh, where `set -- $var` doesn't word-split. Run render
   loops through bash (`run_tests.sh` does). That's why the first DECAY sweep looked like DECAY did nothing.
5. **Where the singing lands.** The two rooms (L/R) are cross-fed, so the loop only sings where their combs
   line up, near f ≈ 1 / (B − A). With B purely relative (A·(1 + 0.15)), that's ≈ 7 / SIZE: 175 Hz at
   40 ms but 4.6 kHz at 1.5 ms, which the user heard as a high-pitched screech at short sizes above DECAY
   84%. MOD DEPTH none did the same at any size (modulation is relative, so it can't smear a tiny line).
   The fix is a floor on the offset (3 ms·width) plus a shared-path damp that closes only near the edge:
   the reverb below DECAY 0.7 is unchanged. `check_renders.py` asserts tiny unmodulated rooms sing with a
   centroid under 1.6 kHz (they read about 700 Hz).
6. **Checked against a pedal demo** (2026-12-31, <https://www.youtube.com/watch?v=tv5TbGTJ_dI>; clean guitar at
   1:33, knobs visible). At 5:03 (size 11:00, ratio 2:00, tone 11:00, decay 3:30) its caption says it
   self-oscillates; ours died away. In stereo most rooms didn't sing even at DECAY 1, because the cross-feed
   between rooms of different lengths cancels part of the loop. Hence the steeper g past 0.8 and the cross-feed
   fade; raising g alone wasn't enough. Judge singing in stereo, not only in mono. The pedal's hiss sat roughly
   40 dB under the playing (amp included), ours at NOISE 1 about 70: hence the wider NOISE range. The demo couldn't
   calibrate SIZE, RATIO or tail lengths: the guitar's sustain hides them.

## Testing

```bash
FX_RACK=../fx-vehka-v2 test/run_tests.sh [path/to/norns-checkout] ["tag ..."]   # defaults: ../norns, "v2.9.4 origin/main"
```

The Lua stages (core export, script harness, fx v1 and rack harnesses) run once per core: stable v2.9.4 and master (`origin/main`, 3.x) by default, each with a fresh data folder; the previews and SuperCollider stages use the first. A ref missing from the checkout is skipped (`git fetch` in ../norns). The owner's norns follows master (2026-12-21).

1. `luac -p`.
2. `harness.lua` against the real norns `paramset`/`controlspec` from the tag: every engine command is
   banged with the right units and defaults; the Lua `delays` matches the engine's shape; full encoder sweeps
   on every page; K2+E1/E2/E3 toggles; bypass; field/trails; formatters (`equal`, `flat`, `sings`); 600
   animation frames with valid screen levels and no NaNs; the monitor muted and restored; the session
   round-trips with bypass forced off.
3. `frame.lua` + `raster.py` render previews (`play`, `hero`, `room`, `ratio_cw`, `ratio_ccw`, `tiny`,
   `tile`, `cork`, `dry_room`, `bounce`, `sing`, `toggles`, `bypass`). The README picture (`householder.png`) is a screenshot the user took on the device: don't overwrite it with `hero`.
4. Engine: compiles with a stub `CroneEngine`, then NRT-renders `render.scd` (a noise burst at 0.1 s into
   both inputs, then a pulsed 440 Hz tone into the left only from 4 s; optional bypass at 7 s) 17 times.
   `check_renders.py` asserts: DECAY 0 is one reflection; the tail grows with DECAY and SIZE; DECAY 1 sings
   on its own with a peak under 1.0; tiny unmodulated rooms (1.5 and 4 ms) sing a note (centroid < 1.6 kHz); small stereo rooms sing at 0.85; NOISE 1 is loud hiss; the TONE extremes don't sing at 0.6; stereo blooms a left-only tone
   into the right; mono is identical on both sides; mono > stereo is wide (corr < 0.8) and centred; bypass
   with trails off is exactly the dry.
5. fx mod (`FX_CHECKOUT`, default `../fx`, with remote `upstream` = sixolet/fx): `mod_harness.lua` plus
   `fx.scd`, as in shallows. Rack (`FX_RACK`): `mod_rack_harness.lua` plus `fx_rack.scd`. Volume_db −6 at
   4 s should halve the RMS (3–4 s vs 5–6 s, whole pulse periods with the room steady).

Environment notes: local `lua` is 5.5 (the harness shims `math.pow`); Python deps go through
`uv run --with ...`; the norns checkout `../norns` is on a 3.x branch, read stable code with
`git show v2.9.4:<path>` and master with `git show origin/main:<path>`. Target stable v2.9.4 and master (3.x), which the owner's norns follows. The project is a git repo (`main`, no remote yet); commit only when asked.

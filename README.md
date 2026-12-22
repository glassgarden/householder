# householder

A bucket brigade reverb for norns. Three modulated, band-limited delay lines feed back into one another so that **each line hears only the other two**. That's the "Householder" feedback matrix, which builds echo density quickly from very few lines. It does large halls, shower stalls, spring-like flavours, a semblance of plate, unrealistically small rooms, and rooms that sit close to flanging. Turn DECAY past about 80% and the room starts to sing.

![householder display](householder.png)

It's an homage to the signal flow of the Fairfield Circuitry _Placeholder_ (an analogue BBD reverb), rebuilt in SuperCollider. It is not a circuit model, and it has no affiliation with Fairfield. Unlike the pedal it's stereo: there's one room per side, and the two rooms are cross-fed.

```txt
            ┌──────────── -g (own path, out of phase) ─────────┐
in ─ stage ─┼─(+)─ BBD 1 ─┬────────────────────────────────────┤
            ├─(+)─ BBD 2 ─┼── sum ─ TONE tilt ─┬─ HI CUT ─ MIX ─ VOLUME ─ out
            └─(+)─ BBD 3 ─┘                    │
               └──────── +g (shared path, in phase) ───────────┘
```

## Install

On maiden, run:

```sh
;install https://github.com/glassgarden/householder
```

or copy the repository to your `dust/code` folder.

1. Run **SYSTEM > RESTART** once, so SuperCollider compiles `lib/Engine_Householder.sc`.
2. Select `householder` from the script list.

householder mutes the system **monitor** level while it runs, because the engine supplies the dry signal itself (for MIX and bypass). Your previous monitor level comes back when you leave the script.

## Controls

|            |                                                   |
| ---------- | ------------------------------------------------- |
| E1         | page: SIZE·RATIO / DECAY·TONE / MIX·VOLUME        |
| E2 / E3    | the two lit knobs                                 |
| K2         | bypass (the room rings out)                       |
| hold K3    | the toggles: E1 mod depth, E2 mod type, E3 hi cut |

## The screen

You're sitting in the room: the chair at the front is you.

- **Walls:** one wall per delay line, as far away as the line is long. SIZE moves them all. RATIO pulls lines 2 and 3 away from line 1 or brings them closer, and fans them out to the sides, so an uneven room looks staggered. At noon the three walls are one. Each wall lights up with its line's level and holds the light longer as DECAY goes up. With modulation on, the walls sway. When the room sings, they hum.
- **Wavefronts:** each sound you play travels into the room as a frame moving away from you. With DECAY up it bounces off the back wall and comes back, crossing the room as many as five times and growing dimmer on each crossing. At DECAY 0 it goes in once and is gone.
- **Surfaces:** TONE sets the room's material. Turned towards bright, the floor and ceiling are ceramic tile and the wavefronts reflect brightly. Turned towards dark, everything is cork and the wavefronts come back dull. Around noon the room is bare.
- **Toggles:** the three little switches at the top right, as on the panel.
- **Knob strip:** all six panel knobs; the lit pair is on the current page. The values show for a moment after you turn a knob or change page.

## Params

**HOUSEHOLDER**: these mirror the panel.

- **size:** the reference delay (line 1), from 1.5 ms (tiny rooms, close to flanging) to 150 ms (slap-back range). Longer lines are also darker, as on a real BBD.
- **ratio:** lines 2 and 3 relative to line 1. At noon all three are equal. Turning clockwise lengthens them (up to about 1 : 1.9 : 2.8) and turning counter-clockwise shortens them. Simple ratios flutter; odd ones diffuse.
- **decay:** the gain of all four feedback paths. At 0 you get a single reflection. The tail grows to about 75%, the room starts to sing around 80%, and from there up it's well into self-oscillation. The pitch it sings depends on SIZE: tiny rooms sing higher notes, big ones low. A loud input pushes the singing aside.
- **tone:** a tilt filter around 500 Hz, flat at noon. It sits in the main feedback path as well as the wet output, so it shapes how each band decays. Cork (counter-clockwise) cuts highs; tile (clockwise) cuts lows. The tail is longest at noon.
- **mix:** dry ↔ wet, as an equal-power crossfade.
- **volume:** output level; 0 dB is unity.
- **mod depth:** _none_, _slight_ or _more_ delay-time modulation. Each line moves on its own, which smears the echoes and keeps self-oscillation from settling.
- **mod type:** _cyclical_ (slow sines), _random_ (smooth wandering) or _both_.
- **hi cut:** a first-order low pass on the wet output: _open_ (8 kHz), _slight_ (4 kHz) or _more_ (2 kHz).

**INSIDE**: the trims you'd find inside the box, and the stereo parts.

- **input stage:** pad −6 dB, normal, or boost +6 dB, each into a soft clip.
- **bbd noise:** hiss inside the delay lines. There's no companding, so it builds up with DECAY.
- **field:** how the two inputs and outputs are used.
  - _mono_: sums L+R and gives the same result on both outputs, like the pedal.
  - _stereo_ (default): L goes into the left room and R into the right. Each side blooms into the other through the cross-fed shared paths.
  - _mono > stereo_: sums L+R into both rooms, for a wide room from one guitar in either jack.
- **width:** how much longer the right room's lines are than the left's (up to 30%, and never less than 3 ms at full width, so tiny rooms are wide too). At 0 the rooms are twins; higher values sound wider.
- **bypass trails:** _on_ (default): in bypass the input stops feeding the room and the tail rings out. If the room is singing, it keeps singing until you turn DECAY down. _off_: the wet is muted with the bypass.
- **dry monitor:** _muted_ (default) or _system level_. The norns input monitor sends dry input straight to the outputs, beside the engine, so with it up even 100% wet still sounds dry. householder mutes it while running and restores your MIX setting on exit.
- **bypass**

**FX SENDS**: these appear only when the [fx mod](https://splines.cc/guides/fx/) is installed and enabled.

- **send a** / **send b:** how much of householder's output goes to the effects in the fx mod's _send a_ and _send b_ slots. The sends take the final output, after VOLUME.

Your settings are saved when you leave the script (or put norns to sleep) and restored the next time you load it. Bypass always starts off. Only the script's own settings are kept: norns' reverb, compressor and mix stay as you left them. This session file is separate from your presets: save and load PSETs from PARAMS as usual. Every param can be MIDI-mapped with PMAP.

## As an effect in other scripts

householder is also an effect for the [fx mod](https://splines.cc/guides/fx/), so you can put the room on any script that uses a SuperCollider engine (or nb voices).

1. Install the fx mod in `dust/code/fx`: sixolet's original, the sonocircuit fork, or vehka's rack (`v2` branch). On the rack, householder is a native unit: place it from the rack page or its **slot**, as with any other effect.
2. In **SYSTEM > MODS**, enable **fx** and **householder**, then **SYSTEM > RESTART**.
3. Load any script. In PARAMS, open the **fx householder** group and set **slot**:
   - **insert**: processes the script's whole output. **dry/wet** appears and works like MIX.
   - **send a** / **send b**: processes only what the script sends to that bus. The return is added to the dry sound, so it's a classic reverb send.

For quick access, open **SYSTEM > MODS > HOUSEHOLDER** (K3 on the mod's name) while a script runs. **E2** picks a control (SLOT, SIZE, RATIO, DECAY, TONE, MIX, VOLUME, MOD DEPTH, MOD TYPE, HI CUT), **E3** changes it, and **K2** goes back. It edits the same params as the PARAMS group, so PSETs and MIDI mapping still work. The page shows a still version of the script's room: the walls follow SIZE and RATIO, the surfaces follow TONE, and DECAY draws a trail of echoes (with the walls doubled once it sings).

The group has everything but MIX and bypass: the slot's dry/wet and _none_ do those jobs.

The effect's settings are saved in the host script's PSETs. They aren't restored when a script starts: each script load starts with the defaults and the slot at _none_.

Without the fx mod, nothing changes: the householder script works as before and the mod stays off.

## Credits

The topology follows Fairfield Circuitry's published block diagram for the _Placeholder_, which is after Jot's Householder feedback matrix ("Digital delay networks for designing artificial reverberators", 1991). This script is an independent reimplementation.

#!/usr/bin/env bash
# Offline checks for householder (no norns needed).
# usage: test/run_tests.sh [path/to/norns-checkout] ["tag ..."]   (default checkout: ../norns, then ../../norns)
# env: FX_CHECKOUT (sixolet/fx-style checkout, default ../fx), FX_RACK (vehka/fx v2 checkout, optional)
# needs: lua + luac (5.3+), git; optional: sclang/scsynth, uv (for numpy/soundfile/pillow)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$(dirname "$HERE")"
if [ -n "${1:-}" ]; then NORNS="$1"
elif [ -d "$PROJ/../norns" ]; then NORNS="$PROJ/../norns"
else NORNS="$PROJ/../../norns"; fi
# the Lua stages run on every core in TAGS: stable and master (3.x) by default
TAGS="${2:-v2.9.4 origin/main}"
FIRST="${TAGS%% *}"
OUT="$(mktemp -d -t householder-test-XXXX)"
echo "== output: $OUT"

echo "== lua syntax"
luac -p "$PROJ/householder.lua" "$PROJ/lib/householder_engine.lua" "$PROJ/lib/mod.lua" "$PROJ/lib/mod_menu.lua"

# the core's Lua, then the harnesses that run against it (script, fx v1, fx rack)
lua_stages() {
  echo "== norns core $TAG"
  rm -rf "$OUT/core" "$OUT/data"; mkdir -p "$OUT/core"
  git -C "$NORNS" archive "$TAG" lua | tar -x -C "$OUT/core"

  echo "== lua harness (params, actions, enc/key, toggles, animation clock, session, monitor)"
  status=0
  lua "$HERE/harness.lua" "$OUT/core" "$PROJ" "$OUT/data/" > "$OUT/harness.log" 2>&1 || status=$?
  grep -v "clobber\|maintainer\|collision\|^!!!\|^pset >>" "$OUT/harness.log" || true
  [ "$status" = 0 ] || { echo "lua harness failed ($TAG)"; exit 1; }

  FX="${FX_CHECKOUT:-$PROJ/../fx}"
  if [ -f "$FX/lib/fx.lua" ]; then
    echo "== fx mod effect: lib/mod.lua against $FX/lib/fx.lua"
    lua "$HERE/mod_harness.lua" "$OUT/core" "$PROJ" "$FX" "$OUT"
    if command -v uv >/dev/null; then
      uv run -q --no-project --with pillow python -I "$HERE/raster.py" "$OUT" menu_nofx menu_noscript menu_slot menu_decay menu_mix menu_tile menu_cork
      echo "   $OUT/{menu_nofx,menu_noscript,menu_slot,menu_decay,menu_mix,menu_tile,menu_cork}.png"
    fi
  else
    echo "== fx mod effect: no fx checkout at $FX (set FX_CHECKOUT), skipped"
  fi

  # vehka/fx (the rack, v2 branch): set FX_RACK to a checkout of it
  FX_RACK="${FX_RACK:-}"
  if [ -n "$FX_RACK" ] && [ -f "$FX_RACK/lib/core.lua" ]; then
    echo "== fx rack (vehka/fx): lib/mod.lua against $FX_RACK/lib/core.lua"
    lua "$HERE/mod_rack_harness.lua" "$OUT/core" "$PROJ" "$FX_RACK"
  fi
}
for TAG in $TAGS; do
  if ! git -C "$NORNS" rev-parse -q --verify "$TAG^{commit}" >/dev/null; then
    echo "== norns core $TAG: not in $NORNS (git fetch there?), skipped"
    continue
  fi
  lua_stages
done
# the later stages (previews, SuperCollider) use the first core
TAG="$FIRST"
rm -rf "$OUT/core"; mkdir -p "$OUT/core"
git -C "$NORNS" archive "$TAG" lua | tar -x -C "$OUT/core"

if command -v uv >/dev/null; then
  echo "== screen preview"
  mkdir -p "$OUT/framedata"
  lua "$HERE/frame.lua" "$OUT/core" "$PROJ" "$OUT" 2>&1 | grep -v "^pset >>" || true
  uv run -q --no-project --with pillow python -I "$HERE/raster.py" "$OUT" play hero room ratio_cw ratio_ccw tiny tile cork dry_room bounce sing toggles bypass
  echo "   $OUT/{play,hero,room,ratio_cw,ratio_ccw,tiny,tile,cork,dry_room,bounce,sing,toggles,bypass}.png"
fi

if command -v sclang >/dev/null; then
  echo "== engine compile + NRT renders"
  mkdir -p "$OUT/stub"
  cp "$HERE/CroneEngineStub.sc.stub" "$OUT/stub/CroneEngineStub.sc"
  cat > "$OUT/lang.yaml" <<YAML
includePaths:
  - $OUT/stub
  - $PROJ/lib
excludePaths: []
postInlineWarnings: false
YAML
  # name, then control/value pairs (render.scd): a burst at 0.1 s, a left-only tone from 4 s
  runs=(
    "d0 decay 0" "d50 decay 0.5" "d70 decay 0.7" "d100 decay 1"
    "big decay 0.5 size 0.12" "t0 decay 0.6 tone 0" "t1 decay 0.6 tone 1"
    "mono decay 0.6 field 0" "mw decay 0.6 field 2"
    "byp decay 0.6 trails 0 bypassAt7 1" "dry mix 0"
    "tiny decay 1 depth 0 size 0.0015" "tiny4 decay 1 depth 0 size 0.004"
    "sing85 decay 0.85 size 0.0095 ratio 0.7 tone 0.4" "sing85b decay 0.85 size 0.0024"
    "n20 noise 0.2" "n100 noise 1"
  )
  for run in "${runs[@]}"; do
    set -- $run; name=$1; shift
    (cd "$OUT" && timeout 120 sclang -l "$OUT/lang.yaml" "$HERE/render.scd" "$OUT" "$name.wav" "$@" > "$OUT/render-$name.log" 2>&1) || true
    grep -q "RENDER DONE" "$OUT/render-$name.log" || { echo "render $name failed, see $OUT/render-$name.log"; exit 1; }
  done
  if command -v uv >/dev/null; then
    uv run -q --no-project --with numpy --with soundfile python -I "$HERE/check_renders.py" "$OUT"
  fi
  # fx mod effect: compiled beside each fx framework variant (needs a checkout of the fx mod with
  # remote "upstream" = sixolet/fx; the default branch is the sonocircuit-style fork)
  if [ -d "$FX/lib" ]; then
    mkdir -p "$OUT/fx_fork" "$OUT/fx_original"
    cp "$FX"/lib/*.sc "$OUT/fx_fork/"
    git -C "$FX" archive upstream/main lib 2>/dev/null | tar -x -C "$OUT/fx_original" --strip-components=1 || true
    for v in fork original; do
      ls "$OUT/fx_$v"/*.sc >/dev/null 2>&1 || { echo "-- fx $v: no sources, skipped"; continue; }
      echo "-- fx mod effect, $v framework"
      sed "s|excludePaths|  - $OUT/fx_$v\nexcludePaths|" "$OUT/lang.yaml" > "$OUT/lang_fx_$v.yaml"
      mkdir -p "$OUT/fx_$v/out"
      (cd "$OUT" && timeout 120 sclang -l "$OUT/lang_fx_$v.yaml" "$HERE/fx.scd" "$OUT/fx_$v/out" "$v" > "$OUT/render-fx-$v.log" 2>&1) || true
      grep "^OK\|^FAIL\|CHECKS" "$OUT/render-fx-$v.log" || { echo "fx render failed, see $OUT/render-fx-$v.log"; exit 1; }
      grep -q "CHECKS PASSED" "$OUT/render-fx-$v.log" || exit 1
    done
  fi
  if [ -n "$FX_RACK" ] && [ -f "$FX_RACK/lib/FxUnit.sc" ]; then
    echo "-- fx rack effect (vehka/fx): native unit, def, NRT render"
    mkdir -p "$OUT/fx_rack/out"
    cp "$FX_RACK"/lib/*.sc "$OUT/fx_rack/"
    sed "s|excludePaths|  - $OUT/fx_rack\nexcludePaths|" "$OUT/lang.yaml" > "$OUT/lang_fx_rack.yaml"
    (cd "$OUT" && timeout 120 sclang -l "$OUT/lang_fx_rack.yaml" "$HERE/fx_rack.scd" "$OUT/fx_rack/out" > "$OUT/render-fx-rack.log" 2>&1) || true
    grep "^OK\|^FAIL\|CHECKS" "$OUT/render-fx-rack.log" || { echo "fx rack render failed, see $OUT/render-fx-rack.log"; exit 1; }
    grep -q "CHECKS PASSED" "$OUT/render-fx-rack.log" || exit 1
    if command -v uv >/dev/null; then
      uv run -q --no-project --with numpy --with soundfile python -I -c "
import sys, numpy as np, soundfile as sf
x, sr = sf.read(sys.argv[1]); assert not np.isnan(x).any()
a, b = [np.sqrt((x[int(t0*sr):int(t1*sr)]**2).mean()) for t0, t1 in ((3.0, 4.0), (5.0, 6.0))]
print(f'   rack render: rms {a:.3f} -> {b:.3f} after volume_db -6 (ratio {b/a:.2f}, expect ~0.5)')
assert 0.4 < b / a < 0.6" "$OUT/fx_rack/out/fx_rack.wav"
    fi
  fi
fi
echo "== done"

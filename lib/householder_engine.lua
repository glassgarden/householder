-- params for Engine_Householder
-- actions drive the engine; the host script decides when to bang / load PSETs.

local Householder = {}

Householder.specs = {
  size   = controlspec.new(1.5, 150, 'exp', 0, 40, 'ms'),
  ratio  = controlspec.new(0, 1, 'lin', 0, 0.5, ''),
  decay  = controlspec.new(0, 1, 'lin', 0, 0.55, ''),
  tone   = controlspec.new(0, 1, 'lin', 0, 0.5, ''),
  mix    = controlspec.new(0, 1, 'lin', 0, 0.35, ''),
  volume = controlspec.new(-40, 12, 'lin', 0, 0, 'dB'),
  noise  = controlspec.new(0, 1, 'lin', 0, 0.2, ''),
  width  = controlspec.new(0, 1, 'lin', 0, 0.5, ''),
  send   = controlspec.new(0, 1, 'lin', 0, 0, ''),
}

-- the six front-panel knobs, in the order of the screen's knob strip (E1 pages through pairs)
Householder.panel = {
  { id = 'householder_size',   label = 'SIZE' },
  { id = 'householder_ratio',  label = 'RATIO' },
  { id = 'householder_decay',  label = 'DECAY' },
  { id = 'householder_tone',   label = 'TONE' },
  { id = 'householder_mix',    label = 'MIX' },
  { id = 'householder_volume', label = 'VOLUME' },
}

-- the three panel toggles. Option order is PSET-stable: append only, never reorder.
-- The engine takes the option index - 1 (depth, modtype) or the cutoff in Hz (hicut).
Householder.depth_options = { 'none', 'slight', 'more' }
Householder.modtype_options = { 'cyclical', 'both', 'random' }
Householder.hicut_options = { 'open 8k', 'slight 4k', 'more 2k' }
Householder.hicut_hz = { 8000, 4000, 2000 }
Householder.switches = {
  { id = 'householder_depth',   label = 'DEPTH',  short = { '0', '1', '2' } },
  { id = 'householder_modtype', label = 'TYPE',   short = { 'C', 'M', 'R' } },
  { id = 'householder_hicut',   label = 'HI CUT', short = { '0', '1', '2' } },
}

Householder.input_options = { 'pad -6dB', 'normal', 'boost +6dB' }
Householder.input_db = { -6, 0, 6 }
Householder.field_options = { 'mono', 'stereo', 'mono > stereo' }

-- the three line lengths in seconds, as the engine computes them (Engine_Householder.delays):
-- line 1 is SIZE, lines 2 and 3 are scaled by RATIO (equal at noon). Keep the two in step.
function Householder.delays(size_s, ratio)
  local r = 2 ^ ((ratio - 0.5) * 3)
  local d = { size_s, size_s * r ^ 0.618, size_s * r }
  for i = 1, 3 do d[i] = util.clamp(d[i], 0.0015, 0.3) end
  return d
end

local function pct(p) return string.format('%d%%', math.floor(p:get() * 100 + 0.5)) end

-- param formatters, shared with the fx mod effect (lib/mod.lua)
Householder.fmt = {
  pct = pct,
  size = function(p)
    local v = p:get()
    return v < 10 and string.format('%.1f ms', v) or string.format('%d ms', math.floor(v + 0.5))
  end,
  ratio = function(p)
    local v = p:get()
    if math.abs(v - 0.5) < 0.005 then return 'equal' end
    local r = 2 ^ ((v - 0.5) * 3)   -- as in Householder.delays, before the clamp
    return string.format('1:%.2f:%.2f', r ^ 0.618, r)
  end,
  decay = function(p)
    local v = p:get()
    if v <= 0.005 then return 'one reflection' end
    if v >= 0.8 then return string.format('%d%% sings', math.floor(v * 100 + 0.5)) end
    return pct(p)
  end,
  tone = function(p)
    local v = p:get()
    if math.abs(v - 0.5) < 0.01 then return 'flat' end
    local amt = math.floor(math.abs(v - 0.5) * 200 + 0.5)
    return string.format('%s %d%%', v < 0.5 and 'cork' or 'tile', amt)
  end,
  mix = function(p)
    local v = p:get()
    if v <= 0.005 then return 'dry' end
    if v >= 0.995 then return 'wet' end
    return string.format('%d%% wet', math.floor(v * 100 + 0.5))
  end,
  volume = function(p) return string.format('%+.1f dB', p:get()) end,
}
local fmt = Householder.fmt

-- put the input monitor back to the user's system MIX setting
function Householder.restore_monitor()
  local db = params.lookup['monitor_level'] and params:get('monitor_level') or norns.state.mix.monitor
  audio.level_monitor(util.dbamp(db))
end

-- the fx mod (sixolet/fx, the sonocircuit fork or vehka's rack) is installed in dust/code/fx;
-- mods load at boot, so is_loaded() is true only when it's enabled and norns has restarted since
function Householder.fx_mod_loaded()
  local ok, mods = pcall(require, 'core/mods')
  return ok and type(mods) == 'table' and mods.is_loaded ~= nil and mods.is_loaded('fx') or false
end

function Householder.add_params(on_change)
  local function changed() if on_change then on_change() end end
  local function ctl(id, name, spec, fn, formatter)
    params:add_control(id, name, spec, formatter)
    params:set_action(id, function(v) fn(v); changed() end)
  end
  local function opt(id, name, options, default, fn)
    params:add_option(id, name, options, default)
    params:set_action(id, function(i) fn(i); changed() end)
  end

  params:add_separator('householder_panel', 'HOUSEHOLDER')
  ctl('householder_size', 'size', Householder.specs.size, function(v) engine.size(v / 1000) end, fmt.size)
  ctl('householder_ratio', 'ratio', Householder.specs.ratio, function(v) engine.ratio(v) end, fmt.ratio)
  ctl('householder_decay', 'decay', Householder.specs.decay, function(v) engine.decay(v) end, fmt.decay)
  ctl('householder_tone', 'tone', Householder.specs.tone, function(v) engine.tone(v) end, fmt.tone)
  ctl('householder_mix', 'mix', Householder.specs.mix, function(v) engine.mix(v) end, fmt.mix)
  ctl('householder_volume', 'volume', Householder.specs.volume,
    function(v) engine.volume(util.dbamp(v)) end, fmt.volume)
  opt('householder_depth', 'mod depth', Householder.depth_options, 2, function(i) engine.depth(i - 1) end)
  opt('householder_modtype', 'mod type', Householder.modtype_options, 2, function(i) engine.modtype(i - 1) end)
  opt('householder_hicut', 'hi cut', Householder.hicut_options, 1,
    function(i) engine.hicut(Householder.hicut_hz[i]) end)

  params:add_separator('householder_inside', 'INSIDE')
  opt('householder_input', 'input stage', Householder.input_options, 2,
    function(i) engine.input(Householder.input_db[i]) end)
  ctl('householder_noise', 'bbd noise', Householder.specs.noise, function(v) engine.noise(v) end, pct)
  opt('householder_field', 'field', Householder.field_options, 2, function(i) engine.field(i - 1) end)
  ctl('householder_width', 'width', Householder.specs.width, function(v) engine.width(v) end, pct)
  opt('householder_trails', 'bypass trails', { 'off', 'on' }, 2, function(i) engine.trails(i - 1) end)
  -- the system input monitor sends dry input straight to the outputs, beside the engine;
  -- muting it here never writes the saved system mix level (see Householder.restore_monitor)
  opt('householder_monitor', 'dry monitor', { 'muted', 'system level' }, 1, function(i)
    if i == 1 then audio.level_monitor(0) else Householder.restore_monitor() end
  end)
  params:add_binary('householder_bypass', 'bypass', 'toggle', 0)
  params:set_action('householder_bypass', function(v) engine.bypass(v); changed() end)

  -- sends to the fx mod's "send a" / "send b" effects; inserts need nothing from us
  if Householder.fx_mod_loaded() then
    params:add_separator('householder_fx', 'FX SENDS')
    ctl('householder_send_a', 'send a', Householder.specs.send, function(v) engine.send_a(v) end, pct)
    ctl('householder_send_b', 'send b', Householder.specs.send, function(v) engine.send_b(v) end, pct)
  end
end

return Householder

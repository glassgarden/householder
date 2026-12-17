-- householder as an effect for the norns fx mod (sixolet/fx, the sonocircuit fork or vehka's rack):
-- puts the room on any script's output (insert) or on its send a / send b.
-- Enable both "fx" and "householder" in SYSTEM > MODS, then restart. The SuperCollider side is
-- lib/FxHouseholder.sc. The effect's params appear in every script, in the "fx householder"
-- group, and on the SYSTEM > MODS > HOUSEHOLDER page (lib/mod_menu.lua).

local mods = require 'core/mods'

local NAME = mods.this_name -- the folder name, normally "householder"
local SUBPATH = '/fx_householder' -- must match FxHouseholder.subPath

-- without the fx framework there's nothing to plug into: stay quiet rather than fail the mod load.
-- The SYSTEM > MODS page (lib/mod_menu.lua) is registered either way, so it can say why.
local unavailable
if not util.file_exists(_path.code .. 'fx/lib/fx.lua') then
  unavailable = { 'needs the fx mod:', 'install it in dust/code/fx' }
elseif not mods.is_enabled('fx') then
  unavailable = { 'needs the fx mod:', 'enable fx, then restart' }
end
mods.menu.register(NAME, require(NAME .. '/lib/mod_menu')(unavailable))
if unavailable then
  print(NAME .. ': ' .. table.concat(unavailable, ' ') .. '; the householder effect is off')
  return {}
end

local Fx = require 'fx/lib/fx'
local HH = require(NAME .. '/lib/householder_engine')
local specs, fmt = HH.specs, HH.fmt

-- vehka/fx (the rack) has a declarative API: it makes the group, slot, dry/wet ("fx_householder_mix")
-- and bypass itself, adds the params after the script's init, restores them and places the unit.
-- SC side: the native unit \householder (FxHouseholder.rackField). Values arrive at SC as the params
-- hold them, so the controls whose units differ get keys of their own (volume_db, size_ms and the
-- option indexes *_i) under the same param IDs as the v1 path below.
if Fx.register then
  local unit = Fx.register {
    name = 'householder',
    title = 'fx householder',
    params = {
      { id = 'size_ms', param_id = 'fx_householder_size', name = 'size', spec = specs.size, formatter = fmt.size },
      { id = 'ratio', name = 'ratio', spec = specs.ratio, formatter = fmt.ratio },
      { id = 'decay', name = 'decay', spec = specs.decay, formatter = fmt.decay },
      { id = 'tone', name = 'tone', spec = specs.tone, formatter = fmt.tone },
      { id = 'volume_db', param_id = 'fx_householder_volume', name = 'volume', spec = specs.volume, formatter = fmt.volume },
      { id = 'depth_i', param_id = 'fx_householder_depth', name = 'mod depth', type = 'option',
        options = HH.depth_options, default = 2 },
      { id = 'modtype_i', param_id = 'fx_householder_modtype', name = 'mod type', type = 'option',
        options = HH.modtype_options, default = 2 },
      { id = 'hicut_i', param_id = 'fx_householder_hicut', name = 'hi cut', type = 'option',
        options = HH.hicut_options, default = 1 },
      { id = 'input_i', param_id = 'fx_householder_input', name = 'input stage', type = 'option',
        options = HH.input_options, default = 2 },
      { id = 'noise', name = 'bbd noise', spec = specs.noise, formatter = fmt.pct },
      { id = 'field_i', param_id = 'fx_householder_field', name = 'field', type = 'option',
        options = HH.field_options, default = 2 },
      { id = 'width', name = 'width', spec = specs.width, formatter = fmt.pct },
    },
  }
  print(NAME .. ': registered with the fx rack')
  return unit
end

-- sixolet/fx and the sonocircuit fork (v1): our own params, added after the script's init
local FxHouseholder = Fx:new { subpath = SUBPATH }

local function send(key, val)
  osc.send({ 'localhost', 57120 }, SUBPATH .. '/set', { key, val })
end

-- every param here except the slot's own pair, so they can be banged after the script's init
local ids = {}
local function add(id, name, key, spec, formatter, convert)
  params:add_control(id, name, spec, formatter)
  params:set_action(id, function(v) send(key, convert and convert(v) or v) end)
  table.insert(ids, id)
end
local function add_option(id, name, key, options, default, convert)
  params:add_option(id, name, options, default)
  params:set_action(id, function(i) send(key, convert(i)) end)
  table.insert(ids, id)
end
local function index0(i) return i - 1 end

-- param IDs are stable (PSET/PMAP): keep them. 14 params in the group.
function FxHouseholder:add_params()
  ids = {}
  params:add_group('fx_householder', 'fx householder', 14)
  -- slot ("fx_householder_slot") and its dry/wet ("fx_householder_slot_drywet", shown for insert only)
  self:add_slot('fx_householder_slot', 'slot')
  add('fx_householder_size', 'size', 'size', specs.size, fmt.size, function(v) return v / 1000 end)
  add('fx_householder_ratio', 'ratio', 'ratio', specs.ratio, fmt.ratio)
  add('fx_householder_decay', 'decay', 'decay', specs.decay, fmt.decay)
  add('fx_householder_tone', 'tone', 'tone', specs.tone, fmt.tone)
  add('fx_householder_volume', 'volume', 'volume', specs.volume, fmt.volume, util.dbamp)
  add_option('fx_householder_depth', 'mod depth', 'depth', HH.depth_options, 2, index0)
  add_option('fx_householder_modtype', 'mod type', 'modtype', HH.modtype_options, 2, index0)
  add_option('fx_householder_hicut', 'hi cut', 'hicut', HH.hicut_options, 1, function(i) return HH.hicut_hz[i] end)
  add_option('fx_householder_input', 'input stage', 'input', HH.input_options, 2, function(i) return HH.input_db[i] end)
  add('fx_householder_noise', 'bbd noise', 'noise', specs.noise, fmt.pct)
  add_option('fx_householder_field', 'field', 'field', HH.field_options, 2, index0)
  add('fx_householder_width', 'width', 'width', specs.width, fmt.pct)
end

-- After the script's init (its PSET loading and bang are done), so our values are sent here.
-- The name sorts after the fx mod's own "_fx mod post init", which builds the groups and adds the
-- "fx" separator. The slot is banged too: a new script starts at "none", which also clears a slot
-- left over from the previous script (its synth went with the old fx groups).
mods.hook.register('script_post_init', 'fx householder post init', function()
  FxHouseholder:add_params()
  for _, id in ipairs(ids) do params:lookup_param(id):bang() end
  params:lookup_param('fx_householder_slot_drywet'):bang()
  params:lookup_param('fx_householder_slot'):bang()
end)

return FxHouseholder

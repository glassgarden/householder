-- lib/mod.lua and the mods menu page against the vehka/fx rack (v2 branch): the rack's own
-- core builds the params from our declaration, like its script_post_init does.
-- usage: lua mod_rack_harness.lua <norns core dir> <project dir> <vehka fx checkout>
local CORE, PROJ, FX = arg[1], arg[2], arg[3]
math.pow = math.pow or function(a, b) return a ^ b end
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'
tab = require 'lib/tabutil'
controlspec = require 'core/controlspec'
_menu = { binarystates = { triggered = {}, on = {} }, rebuild_params = function() end }
local CODE = os.tmpname() .. '.code/'
local DATA = os.tmpname() .. '.data/'
os.execute('mkdir -p "' .. CODE .. '" "' .. DATA .. '" && ln -s "' .. PROJ .. '" "' .. CODE .. 'householder" && ln -s "' .. FX .. '" "' .. CODE .. 'fx"')
_path = { code = CODE, data = DATA, dust = DATA }
norns = { state = { data = DATA, name = 'test' }, pmap = { data = {} } }
package.path = CODE .. '?.lua;' .. package.path
local ParamSet = require 'core/paramset'
params = ParamSet.new()

local osc_out = {}
osc = { send = function(to, path, args) osc_out[#osc_out + 1] = { path, table.unpack(args or {}) } end }
clock = { run = function() return 1 end, cancel = function() end, get_tempo = function() return 120 end }
audio = setmetatable({}, { __index = function() return function() end end })
softcut = setmetatable({}, { __index = function() return function() end end })
screen = setmetatable({ text_extents = function(t) return #tostring(t) * 4, 6 end },
  { __index = function() return function() end end })
local menu
package.loaded['core/mods'] = {
  this_name = 'householder',
  is_enabled = function(n) return n == 'fx' end,
  is_loaded = function(n) return n == 'fx' end,
  hook = { register = function() end },
  menu = { register = function(name, m) if name == 'householder' then menu = m end end,
    redraw = function() menu.redraw() end, exit = function() end },
}

local unit = require 'householder/lib/mod'
local core = require 'fx/lib/core'
assert(core.units.householder == unit and not unit.legacy, 'not a native rack unit')
assert(core.units.fx_householder == nil, 'v1 unit registered too')
print('OK native rack unit: ' .. #unit.params .. ' params declared')

core.enabled = true
core.add_params()
for _, id in ipairs { 'fx_householder_slot', 'fx_householder_mix', 'fx_householder_bypass', 'fx_householder_size',
  'fx_householder_ratio', 'fx_householder_decay', 'fx_householder_tone', 'fx_householder_volume',
  'fx_householder_depth', 'fx_householder_modtype', 'fx_householder_hicut', 'fx_householder_input',
  'fx_householder_noise', 'fx_householder_field', 'fx_householder_width' } do
  assert(params.lookup[id], 'missing param ' .. id)
end
print('OK rack params', params:string('fx_householder_volume'), params:string('fx_householder_size'),
  params:string('fx_householder_field'))

-- values reach SC under the keys the native unit converts
local function last_set(key)
  for i = #osc_out, 1, -1 do
    local m = osc_out[i]
    if m[1] == '/fx/set' and m[2] == 'householder' and m[3] == key then return m[4] end
  end
end
osc_out = {}
params:set('fx_householder_volume', -6)
params:set('fx_householder_size', 100)
params:set('fx_householder_input', 3)
params:set('fx_householder_field', 3)
params:set('fx_householder_hicut', 2)
params:set('fx_householder_decay', 0.7)
assert(math.abs(last_set('volume_db') + 6) < 1e-6 and math.abs(last_set('size_ms') - 100) < 1e-6, 'volume/size keys')
assert(last_set('input_i') == 3 and last_set('field_i') == 3 and last_set('hicut_i') == 2, 'option keys')
assert(math.abs(last_set('decay') - 0.7) < 1e-6, 'decay key')
print('OK /fx/set keys: volume_db size_ms input_i field_i hicut_i decay')

-- the mods menu page drives the rack's params
assert(menu, 'menu not registered')
menu.redraw()
osc_out = {}
menu.enc(2, -20)
for i = 1, 3 do menu.enc(3, 1) end
assert(params:get('fx_householder_slot') == 4, 'slot not insert')
local placed = false
for _, m in ipairs(osc_out) do if m[1] == '/fx/slot' and m[4] == 'householder' then placed = true end end
assert(placed, 'insert did not place the unit in the rack')
menu.enc(2, 5) -- MIX
local before = params:get('fx_householder_mix')
menu.enc(3, -10)
assert(params:get('fx_householder_mix') < before, 'MIX should edit fx_householder_mix')
for i = 1, 10 do
  menu.enc(2, -20); menu.enc(2, i - 1)
  for d = 1, 100 do menu.enc(3, 1) end
  for d = 1, 200 do menu.enc(3, -1) end
end
print('OK mods menu on the rack: slot places the unit, MIX is fx_householder_mix')
os.execute('rm -rf "' .. CODE .. '" "' .. DATA .. '"')
print('OK rack harness')

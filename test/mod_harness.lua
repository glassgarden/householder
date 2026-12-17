-- lib/mod.lua (the fx mod effect) against the real norns paramset and the fx mod's lib/fx.lua.
-- usage: lua mod_harness.lua <norns core dir> <project dir> <fx mod checkout> [preview out dir]
local CORE, PROJ, FX, OUT = arg[1], arg[2], arg[3], arg[4]
math.pow = math.pow or function(a, b) return a ^ b end
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'
tab = require 'lib/tabutil'
controlspec = require 'core/controlspec'
_menu = { binarystates = { triggered = {}, on = {} }, rebuild_params = function() end }
norns = { state = { data = '/tmp/' }, pmap = { data = {} } }
local ParamSet = require 'core/paramset'

-- dust/code layout: <code>/householder (this project) and <code>/fx
local CODE = os.tmpname() .. '.code/'
os.execute('mkdir -p "' .. CODE .. '" && ln -s "' .. PROJ .. '" "' .. CODE .. 'householder" && ln -s "' .. FX .. '" "' .. CODE .. 'fx"')
_path = { code = CODE }
package.path = CODE .. '?.lua;' .. package.path

local osc_out = {}
osc = { send = function(to, path, args) osc_out[#osc_out + 1] = { path, args[1], args[2] } end }
local hooks = {}
local enabled = { fx = true }
local menu, exited, redraws = nil, 0, 0
package.loaded['core/mods'] = {
  this_name = 'householder',
  is_enabled = function(n) return enabled[n] == true end,
  hook = { register = function(which, name, fn) hooks[which .. ':' .. name] = fn end },
  menu = {
    register = function(name, m) assert(name == 'householder'); menu = m end,
    redraw = function() redraws = redraws + 1; menu.redraw() end,
    exit = function() exited = exited + 1 end,
  },
}

-- screen: valid levels, no NaNs; logs the draw calls for raster.py when a preview is wanted
local log, texts = nil, {}
screen = setmetatable({
  text_extents = function(t) return #tostring(t) * 4, 6 end,
}, { __index = function(_, k) return function(...)
  local a = { ... }
  if k == 'level' then assert(math.type(a[1]) == 'integer' and a[1] >= 0 and a[1] <= 15, 'bad level ' .. tostring(a[1])) end
  for _, v in ipairs(a) do if type(v) == 'number' then assert(v == v, 'NaN to screen.' .. k) end end
  if k:find('^text') then texts[#texts + 1] = a[1] end
  if log then local t = { k }; for _, v in ipairs(a) do t[#t + 1] = tostring(v) end; log:write(table.concat(t, '\t'), '\n') end
end end })
local function draw(name)
  texts = {}
  if OUT and name then log = io.open(OUT .. '/' .. name .. '.txt', 'w') end
  menu.redraw()
  if log then log:close(); log = nil end
  return table.concat(texts, ' | ')
end

local function load_mod()
  package.loaded['householder/lib/mod'] = nil
  package.loaded['householder/lib/householder_engine'] = nil
  hooks = {}
  return require 'householder/lib/mod'
end

-- fx mod not enabled: the mod loads, registers nothing
enabled.fx = false
load_mod()
assert(next(hooks) == nil, 'hooks registered without the fx mod')
assert(menu, 'menu page not registered without the fx mod')
assert(draw('menu_nofx'):find('enable fx'), 'menu should say fx is off')
menu.enc(3, 1); menu.key(3, 1); menu.key(2, 1); assert(exited == 1, 'K2 should exit')
print('OK quiet without the fx mod enabled; menu says why')

enabled.fx = true
load_mod()
params = ParamSet.new() -- no script running yet
assert(draw('menu_noscript'):find('no script'), 'menu should ask for a script')
menu.enc(2, 1); menu.enc(3, 1); menu.key(3, 1)
local post = hooks['script_post_init:fx householder post init']
assert(post, 'post init hook missing')
assert('fx householder post init' > '_fx mod post init', 'must run after the fx mod builds its groups')

-- two script loads in a row, each with a fresh param set (as norns does)
for run = 1, 2 do
  params = ParamSet.new()
  osc_out = {}
  post()
  local slot, last_slot_msg
  local set = {}
  for i, m in ipairs(osc_out) do
    if m[1] == '/fx_householder/slot' then slot = i; last_slot_msg = m[2]
    else assert(m[1] == '/fx_householder/set', 'bad path ' .. m[1]); set[m[2]] = m[3] end
  end
  assert(last_slot_msg == 'none', 'slot not reset to none')
  assert(slot == #osc_out, 'slot must be sent after the values')
  for _, k in ipairs { 'size', 'ratio', 'decay', 'tone', 'volume', 'depth', 'modtype', 'hicut', 'input',
    'noise', 'field', 'width', 'drywet' } do
    assert(set[k] ~= nil, k .. ' not sent on load')
  end
  assert(math.abs(set.size - 0.04) < 1e-9 and set.volume == 1 and set.hicut == 8000 and set.input == 0
    and set.depth == 1 and set.modtype == 1 and set.field == 1, 'converted defaults wrong')
  -- the group holds exactly its params
  local g = params:lookup_param('fx_householder')
  local gi = params.lookup['fx_householder']
  assert(gi + g.n == params.count, 'group count ' .. g.n .. ' vs ' .. (params.count - gi) .. ' params')
  print('OK run ' .. run .. ': ' .. g.n .. ' params, defaults sent, slot none')
end

osc_out = {}
params:set('fx_householder_slot', 4)
params:set('fx_householder_volume', -6)
params:set('fx_householder_size', 100)
params:set('fx_householder_input', 3)
params:set('fx_householder_field', 3)
params:set('fx_householder_hicut', 3)
params:set('fx_householder_depth', 1)
local got = {}
for _, m in ipairs(osc_out) do got[m[2]] = m[3] end
assert(osc_out[1][2] == 'insert', 'slot insert not sent')
assert(math.abs(got.volume - util.dbamp(-6)) < 1e-9, 'volume not in amp')
assert(math.abs(got.size - 0.1) < 1e-9, 'size not in seconds')
assert(got.input == 6 and got.field == 2 and got.hicut == 2000 and got.depth == 0, 'option mapping')
assert(not params.hidden[params.lookup['fx_householder_slot_drywet']], 'dry/wet hidden on insert')
for _, id in ipairs { 'fx_householder_size', 'fx_householder_ratio', 'fx_householder_decay', 'fx_householder_tone',
  'fx_householder_volume', 'fx_householder_noise', 'fx_householder_width' } do
  for d = 1, 300 do params:delta(id, 1) end
  for d = 1, 600 do params:delta(id, -1) end
  assert(type(params:string(id)) == 'string')
end
print('OK actions', params:string('fx_householder_volume'), params:string('fx_householder_size'), params:string('fx_householder_field'))

-- the SYSTEM > MODS page edits the same params
params:set('fx_householder_slot', 1)
osc_out = {}
local shown = draw()
assert(shown:find('SIZE') and shown:find('none'), 'panel: ' .. shown)
menu.enc(2, -20) -- to SLOT
for i = 1, 3 do menu.enc(3, 1) end
assert(params:string('fx_householder_slot') == 'insert', 'E3 on SLOT should reach insert')
assert(osc_out[#osc_out][2] == 'insert')
draw('menu_slot')
menu.enc(2, 1) -- SIZE
local before = params:get('fx_householder_size')
menu.enc(3, 5); assert(params:get('fx_householder_size') > before, 'E3 should raise size')
menu.enc(2, 4) -- MIX
menu.enc(3, -10); assert(draw():find('MIX'))
draw('menu_mix')
menu.enc(2, 4); assert(draw():find('HI CUT'))
menu.enc(2, 10); assert(draw():find('HI CUT'), 'E2 should stop at the last control')
-- sweep every control both ways, drawing each step
for i = 1, 10 do
  menu.enc(2, -20); menu.enc(2, i - 1)
  for d = 1, 200 do menu.enc(3, 1) end
  for d = 1, 400 do menu.enc(3, -1) end
end
params:set('fx_householder_slot', 2)
menu.enc(2, -20); menu.enc(2, 5) -- MIX
assert(draw():find('insert only'), 'MIX outside insert should say so')
osc_out = {}
menu.key(3, 1); menu.key(3, 0)
assert(#osc_out == 0, 'K3 does nothing here')
params:set('fx_householder_slot', 4); params:set('fx_householder_decay', 0.8); params:set('fx_householder_size', 90)
menu.enc(2, -20); menu.enc(2, 3)
draw('menu_decay')
params:set('fx_householder_size', 25); params:set('fx_householder_ratio', 0.9); params:set('fx_householder_tone', 0.9)
params:set('fx_householder_decay', 0.4); draw('menu_tile')
params:set('fx_householder_ratio', 0.15); params:set('fx_householder_tone', 0.1); params:set('fx_householder_decay', 0.95)
params:set('fx_householder_size', 40); draw('menu_cork')
params:set('fx_householder_decay', 0.8); params:set('fx_householder_tone', 0.5); params:set('fx_householder_ratio', 0.5)
print('OK mods menu: ' .. redraws .. ' redraws, ' .. draw())
os.execute('rm -rf "' .. CODE .. '"')
print('OK mod harness')

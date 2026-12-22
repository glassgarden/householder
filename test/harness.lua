-- the householder script against the real norns paramset/controlspec, with a mocked engine,
-- screen, polls and clock. usage: lua harness.lua <norns core dir> <project dir> <data dir>
local CORE, PROJ = arg[1], arg[2]
math.pow = math.pow or function(a, b) return a ^ b end
math.log10 = math.log10 or function(x) return math.log(x, 10) end
_norns = { get_time = function() return 1, 0 end }
audio = { level_monitor = function(l) MON = l end }
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'
tab = require 'lib/tabutil'
controlspec = require 'core/controlspec'
_menu = { binarystates = { triggered = {}, on = {} }, rebuild_params = function() end }
-- a fresh data dir per run (arg[3], from run_tests.sh), so no old session file leaks in
local DATA = arg[3] or (os.tmpname() .. '.d/')
os.execute('rm -rf "' .. DATA .. '" && mkdir -p "' .. DATA .. '"')
norns = { state = { data = DATA, mix = { monitor = -6 } }, pmap = { data = {} } }
local ParamSet = require 'core/paramset'
params = ParamSet.new()
local sent = {}
engine = setmetatable({}, { __index = function(_, k) return function(...) sent[k] = { ... } end end })
local nprim = 0
screen = setmetatable({
  level = function(l) assert(math.type(l) == 'integer' and l >= 0 and l <= 15, 'bad level ' .. tostring(l)) end,
}, { __index = function(_, k) return function(...) nprim = nprim + 1
  for _, v in ipairs({ ... }) do if type(v) == 'number' then assert(v == v, 'NaN to screen.' .. k) end end end end })
local polls = {}
poll = { set = function(name, cb) local p = { cb = cb, start = function() end, stop = function() end }; polls[name] = p; return p end }
local clocks = {}
clock = { run = function(f) clocks[#clocks + 1] = f; return #clocks end, cancel = function() end, sleep = function() end }
function include(p) return dofile(PROJ .. '/' .. p .. '.lua') end
-- pretend the fx mod is enabled so the FX SENDS params get created
package.loaded['core/mods'] = { is_loaded = function(n) return n == 'fx' end }
dofile(PROJ .. '/householder.lua')
params = ParamSet.new()   -- a fresh param set per script load, like norns
init(); assert(MON == 0, 'monitor not muted')
for _, n in ipairs { 'size', 'ratio', 'decay', 'tone', 'mix', 'volume', 'depth', 'modtype', 'hicut',
  'input', 'noise', 'field', 'width', 'trails', 'bypass' } do
  assert(sent[n], 'engine.' .. n .. ' not banged')
end
assert(math.abs(sent.size[1] - 0.04) < 1e-9, 'size not in seconds')
assert(sent.hicut[1] == 8000 and sent.depth[1] == 1 and sent.modtype[1] == 1 and sent.field[1] == 1,
  'switch defaults: slight, both, open, stereo')
assert(sent.send_a and sent.send_b and sent.send_a[1] == 0, 'fx sends not banged at 0')
params:set('householder_send_a', 0.5); assert(sent.send_a[1] == 0.5)
print('OK banged, fx sends', params:string('householder_send_a'))

-- the Lua copy of the line lengths must match the engine's formula
local d = (include('lib/householder_engine')).delays(0.04, 0.5)
assert(d[1] == 0.04 and d[2] == 0.04 and d[3] == 0.04, 'equal at noon')
d = (include('lib/householder_engine')).delays(0.04, 1)
assert(d[3] > d[2] and d[2] > d[1], 'CW lengthens lines 2/3')

local t = 0
local function feed()
  t = t + 1
  polls.hh_line1.cb(0.3 * (1 + math.sin(t * 0.1))); polls.hh_line2.cb(0.01); polls.hh_line3.cb(0)
  polls.hh_wet.cb((t % 40) / 100)
end
local function frames(n) for i = 1, n do feed(); redraw() end end
frames(50)
-- every page, both knobs, full sweeps both ways
for p = 1, 3 do
  enc(1, p == 1 and -5 or 1)
  for i = 1, 120 do enc(2, 1); enc(3, 1); redraw() end
  for i = 1, 240 do enc(2, -1); enc(3, -1); redraw() end
end
-- K3 held: the encoders set the toggles
key(3, 1)
enc(1, 1); assert(params:string('householder_depth') == 'more', 'E1 + K3: depth')
enc(2, 1); assert(params:string('householder_modtype') == 'random', 'E2 + K3: type')
enc(3, 2); assert(sent.hicut[1] == 2000, 'E3 + K3: hi cut 2k')
redraw()
for i = 1, 3 do for s = 1, 5 do enc(i, -1); redraw() end; for s = 1, 5 do enc(i, 1); redraw() end end
key(3, 0)
local p0 = page
enc(2, 1) -- back to knobs
print('OK toggles', params:string('householder_depth'), params:string('householder_modtype'), params:string('householder_hicut'))
key(2, 1); key(2, 0); assert(params:get('householder_bypass') == 1 and sent.bypass[1] == 1); frames(10)
key(2, 1); assert(params:get('householder_bypass') == 0)
for i = 1, 3 do params:set('householder_field', i); frames(3) end
assert(sent.field[1] == 2 and params:string('householder_field') == 'mono > stereo')
params:set('householder_trails', 1); assert(sent.trails[1] == 0)
for _, id in ipairs { 'householder_size', 'householder_ratio', 'householder_decay', 'householder_tone',
  'householder_mix', 'householder_volume', 'householder_noise', 'householder_width' } do
  print(id, params:string(id))
end
params:set('householder_ratio', 0.5); params:set('householder_tone', 0.5); params:set('householder_decay', 0.9)
assert(params:string('householder_ratio') == 'equal' and params:string('householder_tone') == 'flat')
assert(params:string('householder_decay'):find('sings'))
cleanup()
print('OK prims', nprim)

-- the animation clock: 600 frames with bypass in the middle, every toggle combination
clock.sleep = coroutine.yield
params = ParamSet.new()
init(); assert(MON == 0, 'monitor not muted')
local co = coroutine.wrap(clocks[#clocks])
for i = 1, 600 do
  feed()
  if i == 300 then key(2, 1) end
  if i == 400 then key(2, 1) end
  if i % 50 == 0 then
    params:set('householder_depth', (i // 50) % 3 + 1)
    params:set('householder_modtype', (i // 150) % 3 + 1)
    params:set('householder_tone', (i % 7) / 6)
    params:set('householder_size', 1.5 + (i % 11) * 14)
  end
  co()
end
print('OK clock frames, monitor muted while running', MON)
params:set('householder_size', 77); params:set('householder_field', 3); params:set('householder_bypass', 1)
params:set('householder_hicut', 2)
cleanup()
assert(MON and MON > 0, 'monitor not restored'); print('OK monitor restored', MON)

-- session: a fresh script instance restores the settings, with bypass forced off
assert(util.file_exists(DATA .. 'session.pset'), 'session not written')
params = ParamSet.new(); sent = {}
dofile(PROJ .. '/householder.lua')
init()
assert(math.abs(params:get('householder_size') - 77) < 0.01, 'size not restored: ' .. params:get('householder_size'))
assert(params:get('householder_field') == 3 and params:get('householder_hicut') == 2, 'options not restored')
assert(params:get('householder_bypass') == 0 and sent.bypass[1] == 0, 'bypass should start off')
assert(sent.field[1] == 2 and sent.hicut[1] == 4000, 'restored values should reach the engine')
print('OK session restored', params:string('householder_size'), params:string('householder_field'))
cleanup()

-- norns' own params are in the same paramset: the session neither saves nor restores them, not even
-- from a session file written before lib/session.lua, which has them
do
  local function launch(rev)
    params = ParamSet.new()
    params:add_control('rev_return_level', 'rev', controlspec.new(-math.huge, 18, 'db', 0, 0, 'dB'))
    params:add_number('system_number', 'system', 0, 10, 0)
    params:set('rev_return_level', rev); params:set('system_number', 3)
    dofile(PROJ .. '/householder.lua')
    init()
  end
  local FILE = DATA .. 'session.pset'
  launch(-6)
  params:set('householder_volume', -3)
  local vol = params:get('householder_volume')
  cleanup()
  local text = io.open(FILE):read('a')
  assert(text:find('"householder_volume"', 1, true), 'the script\'s own params should be saved')
  assert(not text:find('rev_return_level', 1, true) and not text:find('system_number', 1, true), 'system params saved')
  local fd = io.open(FILE, 'a'); fd:write('"rev_return_level": -6\n"system_number": 9\n"gone": 1\n'); fd:close()
  launch(-20)
  assert(math.abs(params:get('rev_return_level') + 20) < 0.01, 'the session moved the reverb: ' .. params:get('rev_return_level'))
  assert(params:get('system_number') == 3, 'the session moved a system param')
  assert(math.abs(params:get('householder_volume') - vol) < 0.01, 'volume not restored')
  cleanup()
  print('OK session leaves the system params alone')
end

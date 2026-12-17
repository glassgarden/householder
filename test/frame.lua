-- renders screen previews: logs the draw calls of chosen frames for raster.py
-- usage: lua frame.lua <norns core dir> <project dir> <out dir>
local CORE, PROJ, OUT = arg[1], arg[2], arg[3]
math.pow = math.pow or function(a, b) return a ^ b end
_norns = { get_time = function() return 1, 0 end }
audio = { level_monitor = function() end }
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'; tab = require 'lib/tabutil'; controlspec = require 'core/controlspec'
norns = { state = { data = OUT .. '/framedata/' }, pmap = { data = {} } }
_menu = { binarystates = { triggered = {}, on = {} } }
params = require('core/paramset').new()
engine = setmetatable({}, { __index = function() return function() end end })
local log
screen = setmetatable({}, { __index = function(_, k) return function(...)
  if log then local t = { k }; for _, v in ipairs({ ... }) do t[#t + 1] = tostring(v) end; log:write(table.concat(t, '\t'), '\n') end end end })
local polls = {}
poll = { set = function(name, cb) local p = { cb = cb, start = function() end, stop = function() end }; polls[name] = p; return p end }
local clocks = {}
clock = { run = function(f) clocks[#clocks + 1] = f; return 1 end, cancel = function() end, sleep = coroutine.yield }
function include(p) return dofile(PROJ .. '/' .. p .. '.lua') end
math.randomseed(7)
dofile(PROJ .. '/householder.lua')
init()
local co = coroutine.wrap(clocks[1])
-- a decaying tail after a hit every 2 s
local t = 0
local function run(n, scale)
  for i = 1, n do
    t = t + 1
    local env = math.exp(-(t % 60) / 15) * (scale or 1)
    polls.hh_wet.cb(0.4 * env)
    polls.hh_line1.cb(0.5 * env); polls.hh_line2.cb(0.2 * env); polls.hh_line3.cb(0.05 * env)
    co()
  end
end
local function shot(name) log = io.open(OUT .. '/' .. name .. '.txt', 'w'); redraw(); log:close(); log = nil end
run(64); shot('play')
-- the README picture: walls apart, a wavefront half way in
params:set('householder_ratio', 0.85); params:set('householder_size', 22); run(11); shot('hero')
util.time = function() return 1e9 end -- values have gone cold: the room alone
run(5); shot('room')
params:set('householder_ratio', 1); params:set('householder_size', 20); run(5); shot('ratio_cw')
params:set('householder_ratio', 0); params:set('householder_size', 120); run(5); shot('ratio_ccw')
params:set('householder_ratio', 0.7); params:set('householder_size', 3); run(5); shot('tiny')
params:set('householder_size', 60); params:set('householder_tone', 0.95); run(5); shot('tile')
params:set('householder_tone', 0.05); run(5); shot('cork')
params:set('householder_tone', 0.5); params:set('householder_ratio', 0.5); params:set('householder_size', 40)
params:set('householder_decay', 0); run(64); run(7); shot('dry_room')
params:set('householder_decay', 0.75); run(64); run(13); shot('bounce')
params:set('householder_decay', 0.95); run(64); run(9); shot('sing')
params:set('householder_decay', 0.55)
key(3, 1); run(2); shot('toggles'); key(3, 0)
params:set('householder_bypass', 1); run(30); shot('bypass')

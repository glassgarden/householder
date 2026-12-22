-- householder
-- a bucket brigade reverb:
-- three delay lines that
-- only hear each other
--
-- v1.1.0
--
-- E1: page
-- E2/E3: the two lit knobs
-- K2: bypass
-- hold K3: E1 depth, E2 type,
--          E3 hi cut
--
-- more in PARAMS > INSIDE
--
-- space is the place.

engine.name = 'Householder'

local hh = include('lib/householder_engine')
local session = include('lib/session')

-- layout
local W = 128
local ROOM_B = 50            -- floor edge of the room (knob strip below)
local VX, VY = 64, 24        -- vanishing point
local DEPTH_K = 9            -- perspective: a plane at depth p is scaled by 1 / (1 + K p)
local KNOB_Y = 57
local FPS = 30
local HOT = 2.5              -- seconds the values stay up after a turn

local PAGES = { { 1, 2 }, { 3, 4 }, { 5, 6 } }
local page = 1
local touched = { 0, 0, 0, 0, 0, 0 }   -- util.time() of the last turn per panel control
local held3 = false                   -- K3 held: the encoders set the toggles

-- visual state fed by engine polls
local vis = { 0, 0, 0, wet = 0 }      -- each line's level, and the wet output's
local glow = { 0, 0, 0 }              -- per wall: instant rise, slow fall
-- wavefronts: a ring of recent wet levels; front k shows how much the level rose k * WAVE_STEP
-- frames ago, so each hit travels into the room. With DECAY it bounces off the back wall and
-- comes back, up to TRIPS crossings, dimmer each time
local WAVES, WAVE_STEP, TRIPS = 10, 3, 5
local HIST = (WAVES * TRIPS + 1) * WAVE_STEP + 1
local hist, head = {}, 1
local wander = { 0, 0, 0 }            -- random walk per wall, for the "random" modulation
local cork = {}                       -- fixed stipple on the back wall
local grain = {}                      -- fixed stipple on the floor, ceiling and side walls
local hum = { 0, 0, 0 }               -- per wall: the jitter while the room sings
local frame = 0

local ui_clock
local polls = {}

-- session: every setting of the script is saved on exit and restored on the next start, in its own
-- file; norns' own params (reverb, compressor...) aren't (lib/session.lua)
-- (not a numbered PSET, and it doesn't touch the PSET menu's "last" pointer)
local function session_file() return norns.state.data .. 'session.pset' end
local session_ready = false   -- only save after a complete init

-------------------------------------------------------------------------------
-- helpers

local function bypassed() return params:get('householder_bypass') == 1 end

-- level 0..1 from an amplitude: -60 dBFS .. -6 dBFS
local function norm(a)
  if not a or a <= 0 then return 0 end
  return util.clamp((20 * math.log(a, 10) + 60) / 54, 0, 1)
end

-- where a delay of d seconds sits in the room: 0 = at the listener, 1 = farthest
local LOG_SPAN = math.log(0.3 / 0.0015)
local function depth_of(d) return util.clamp(math.log(d / 0.0015) / LOG_SPAN, 0, 1) end

-- the corners of the plane at depth p (0..1), as x0, y0, x1, y1, slid sideways by dx pixels
local function plane(p, dx)
  local s = 1 / (1 + DEPTH_K * p)
  dx = dx or 0
  return VX + dx + (0 - VX) * s, VY + (0 - VY) * s, VX + dx + (W - 1 - VX) * s, VY + (ROOM_B - VY) * s
end

-- how DECAY reads on screen: 0..1 below the singing edge, and how hard it sings above it
local function decay_vis()
  local d = params:get('householder_decay')
  return util.clamp(d / 0.8, 0, 1), util.clamp((d - 0.8) / 0.2, 0, 1)
end

-- the three walls' depths, with the modulation's sway, and their sideways offsets: RATIO
-- fans lines 2 and 3 out from line 1 (left and right), so an even room is one stacked wall
-- and an uneven one is staggered
local FAN = 50
local function wall_depths()
  local d = hh.delays(params:get('householder_size') / 1000, params:get('householder_ratio'))
  local amp = ({ 0, 0.006, 0.02 })[params:get('householder_depth')]
  local kind = params:get('householder_modtype')        -- 1 cyclical, 2 both, 3 random
  local cyc = kind == 3 and 0 or (kind == 2 and 0.7 or 1)
  local rnd = kind == 1 and 0 or (kind == 2 and 0.7 or 1)
  local out = {}
  for i = 1, 3 do
    local sway = math.sin(frame / FPS * 2 * math.pi * (0.5 + i * 0.17) + i) * cyc + wander[i] * rnd
    out[i] = util.clamp(depth_of(d[i]) + sway * amp, 0, 1)
  end
  local dx = { hum[1], 0, 0 }
  dx[2] = (out[2] - out[1]) * -FAN + hum[2]
  dx[3] = (out[3] - out[1]) * FAN + hum[3]
  return out, dx
end

-------------------------------------------------------------------------------
-- frame update (runs at FPS, independent of drawing)

local function tick()
  frame = frame + 1
  local b = bypassed()
  head = head % HIST + 1
  hist[head] = b and 0 or norm(vis.wet)
  -- DECAY: the walls hold their light as long as the room rings, and shake while it sings
  local ring, sing = decay_vis()
  local fall = 0.8 + ring * 0.17
  for i = 1, 3 do
    local v = norm(vis[i])
    glow[i] = v > glow[i] and v or glow[i] * fall
    wander[i] = util.clamp(wander[i] * 0.97 + (math.random() - 0.5) * 0.25, -1, 1)
    hum[i] = (b or sing == 0) and 0 or math.floor((math.random() - 0.5) * 2 * sing * (0.5 + glow[i] * 2) + 0.5)
  end
end

-------------------------------------------------------------------------------
-- drawing

local function rect_path(x0, y0, x1, y1)
  screen.move(x0, y0)
  screen.line(x1, y0)
  screen.line(x1, y1)
  screen.line(x0, y1)
  screen.close()
end

-- the back wall's surface: tiles when bright, cork when dark, bare when flat
local function texture(x0, y0, x1, y1, tone)
  local w, h = x1 - x0, y1 - y0
  if w < 6 or h < 4 then return end
  if tone > 0.6 then
    local n = 2 + math.floor((tone - 0.6) * 10)
    screen.level(2)
    for i = 1, n do
      local x = math.floor(x0 + w * i / (n + 1)) + 0.5
      screen.move(x, y0 + 1)
      screen.line(x, y1 - 1)
      local y = math.floor(y0 + h * i / (n + 1)) + 0.5
      screen.move(x0 + 1, y)
      screen.line(x1 - 1, y)
    end
    screen.stroke()
  elseif tone < 0.4 then
    local n = math.floor((0.4 - tone) / 0.4 * #cork)
    screen.level(2)
    for i = 1, n do
      screen.pixel(math.floor(x0 + 1 + cork[i][1] * (w - 2)), math.floor(y0 + 1 + cork[i][2] * (h - 2)))
    end
    screen.fill()
  end
end

-- the rest of the room's surface, following TONE: tiles on the floor and ceiling when bright,
-- cork all over when dark, bare when flat. deep, dx: the farthest wall
local function surfaces(deep, dx, tone)
  if deep <= 0.02 then return end
  if tone > 0.55 then
    local n = 1 + math.floor((tone - 0.55) / 0.45 * 5 + 0.5)    -- 2..6 seams across
    local fx0, fy0, fx1, fy1 = plane(0)
    local bx0, by0, bx1, by1 = plane(deep, dx)
    screen.level(1)
    for i = 1, n do
      local u = i / (n + 1)
      -- floor and ceiling seams, running to the far wall
      screen.move(fx0 + (fx1 - fx0) * u, fy1); screen.line(bx0 + (bx1 - bx0) * u, by1)
      screen.move(fx0 + (fx1 - fx0) * u, fy0); screen.line(bx0 + (bx1 - bx0) * u, by0)
    end
    -- and the joints across, closer together as they recede
    for k = 1, n do
      local q = deep * k / (n + 1)
      local x0, y0, x1, y1 = plane(q, dx * k / (n + 1))
      screen.move(x0, y1); screen.line(x1, y1)
      screen.move(x0, y0); screen.line(x1, y0)
    end
    screen.stroke()
  elseif tone < 0.45 then
    local n = math.floor((0.45 - tone) / 0.45 * #grain)
    screen.level(1)
    for i = 1, n do
      local g = grain[i]
      -- spread evenly on screen (not in depth, which perspective crowds at the back)
      local sd = 1 / (1 + DEPTH_K * deep)
      local q = (1 / (1 - g[1] * (1 - sd)) - 1) / DEPTH_K
      local x0, y0, x1, y1 = plane(q, dx * q / deep)
      -- the outline of the plane at depth q is the room's cross-section: a point on it is on
      -- the floor, the ceiling or a side wall
      local x, y
      if g[3] == 1 then x, y = x0 + (x1 - x0) * g[2], y1           -- floor
      elseif g[3] == 2 then x, y = x0 + (x1 - x0) * g[2], y0       -- ceiling
      elseif g[3] == 3 then x, y = x0, y0 + (y1 - y0) * g[2]       -- left wall
      else x, y = x1, y0 + (y1 - y0) * g[2] end                    -- right wall
      screen.pixel(math.floor(x), math.floor(y))
    end
    screen.fill()
  end
end

-- a small chair at the front of the room: someone is sitting here
local function chair(b)
  local x, y = VX, ROOM_B - 3
  screen.level(b and 2 or 5)
  screen.move(x - 3, y + 0.5)
  screen.line(x + 2, y + 0.5)
  screen.move(x - 2.5, y)
  screen.line(x - 2.5, y + 3)
  screen.move(x + 1.5, y)
  screen.line(x + 1.5, y + 3)
  screen.move(x + 1.5, y)
  screen.line(x + 1.5, y - 5)
  screen.stroke()
end

local function draw_room(b)
  local depths, dx = wall_depths()
  local far = 1
  for i = 2, 3 do if depths[i] > depths[far] then far = i end end
  local deep, ddx = depths[far], dx[far]
  local bx0, by0, bx1, by1 = plane(deep, ddx)
  local tone = params:get('householder_tone')

  -- the room's edges: front corners to the farthest wall
  screen.level(b and 1 or 3)
  screen.move(0, 0); screen.line(bx0, by0)
  screen.move(W - 1, 0); screen.line(bx1, by0)
  screen.move(W - 1, ROOM_B); screen.line(bx1, by1)
  screen.move(0, ROOM_B); screen.line(bx0, by1)
  screen.stroke()

  if not b then
    surfaces(deep, ddx, tone)
    texture(bx0, by0, bx1, by1, tone)
  end

  -- wavefronts: in to the farthest wall and, with DECAY, back out and in again, dimmer each
  -- crossing. Bright surfaces (TONE CW) reflect harder than cork
  if not b then
    local ring = decay_vis()
    local trips = 1 + math.floor(ring * (TRIPS - 1) + 0.5)
    local fade = 0.35 + ring * 0.5
    local shine = 24 + tone * 18
    for n = 1, WAVES * trips do
      -- only the rise: a hit is one bright front travelling, a steady tail draws nothing
      local idx = head - 1 - n * WAVE_STEP
      local v = (hist[idx % HIST + 1] or 0) - (hist[(idx - WAVE_STEP) % HIST + 1] or 0)
      local trip = (n - 1) // WAVES
      local lvl = math.min(10, math.floor(v * shine * fade ^ trip))
      if lvl >= 1 then
        local k = (n - 1) % WAVES + 1
        if trip % 2 == 1 then k = WAVES + 1 - k end     -- on its way back to the listener
        local f = k / (WAVES + 1)
        screen.level(lvl)
        rect_path(plane(deep * f, ddx * f))
        screen.stroke()
      end
    end
  end

  -- the three walls, one per delay line, lit by the line's level; nearest drawn last
  local order = { 1, 2, 3 }
  table.sort(order, function(a, c) return depths[a] > depths[c] end)
  for _, i in ipairs(order) do
    local lvl = b and 2 or math.floor(3 + glow[i] ^ 0.7 * 12 + 0.5)
    screen.level(util.clamp(lvl, 1, 15))
    rect_path(plane(depths[i], dx[i]))
    screen.stroke()
  end

  chair(b)

  if b then
    screen.level(6)
    screen.move(VX, ROOM_B - 13)
    screen.text_center('out of it')
  end
end

-- three little toggles at the top right, as on the panel: lever up, centre or down
local SWITCH_POS = {
  householder_depth = { 3, 2, 1 },     -- none down, slight centre, more up
  householder_modtype = { 1, 2, 3 },   -- cyclical up, both centre, random down
  householder_hicut = { 2, 1, 3 },     -- open centre, slight up, more down
}
local function draw_switches()
  screen.level(0)
  screen.rect(108, 0, 20, 10)
  screen.fill()
  for i, s in ipairs(hh.switches) do
    local x = 109 + (i - 1) * 6
    screen.level(held3 and 6 or 2)
    screen.move(x + 1.5, 1)
    screen.line(x + 1.5, 9)
    screen.stroke()
    local pos = SWITCH_POS[s.id][params:get(s.id)]
    screen.level(held3 and 15 or 8)
    screen.rect(x, ({ 1, 4, 7 })[pos], 3, 2)
    screen.fill()
  end
end

local function draw_text()
  local now = util.time()
  local pair = PAGES[page]
  local hot = {}
  local any = false
  for row, ctl in ipairs(pair) do
    hot[row] = (now - touched[ctl]) < HOT
    any = any or hot[row]
  end
  if not any then return end
  screen.level(0)
  screen.rect(0, 0, 82, 18)
  screen.fill()
  for row, ctl in ipairs(pair) do
    local c = hh.panel[ctl]
    local y = 7 + (row - 1) * 9
    screen.level(hot[row] and 15 or 5)
    screen.move(1, y)
    screen.text(c.label)
    screen.level(hot[row] and 15 or 4)
    screen.move(33, y)
    screen.text(params:string(c.id))
  end
end

-- K3 held: the three toggles, large
local function draw_toggles()
  screen.level(0)
  screen.rect(14, 12, 100, 33)
  screen.fill()
  screen.level(4)
  rect_path(14.5, 12.5, 113.5, 44.5)
  screen.stroke()
  for i, s in ipairs(hh.switches) do
    local y = 21 + (i - 1) * 9
    screen.level(5)
    screen.move(19, y)
    screen.text('E' .. i .. ' ' .. s.label)
    screen.level(15)
    screen.move(109, y)
    screen.text_right(params:string(s.id))
  end
end

local function draw_knobs(b)
  local lit = {}
  for _, i in ipairs(PAGES[page]) do lit[i] = true end
  for i, c in ipairs(hh.panel) do
    local x = 11 + (i - 1) * 21
    local a = math.pi * 0.75 + params:get_raw(c.id) * math.pi * 1.5
    local on = lit[i] and not held3
    screen.level(on and (b and 6 or 12) or 2)
    screen.move(x + 4, KNOB_Y)   -- start the pen on the circle: cairo joins it to the arc
    screen.circle(x, KNOB_Y, 4)
    screen.stroke()
    screen.level(on and 15 or 4)
    screen.move(x, KNOB_Y)
    screen.line(x + math.cos(a) * 4, KNOB_Y + math.sin(a) * 4)
    screen.stroke()
  end
  -- page marker under the lit pair
  local x0 = 11 + (PAGES[page][1] - 1) * 21
  screen.level(held3 and 1 or (b and 3 or 6))
  screen.move(x0 - 4, 63)
  screen.line(x0 + 25, 63)
  screen.stroke()
end

function redraw()
  local b = bypassed()
  screen.clear()
  screen.aa(0)
  screen.line_width(1)
  draw_room(b)
  draw_switches()
  if held3 then draw_toggles() else draw_text() end
  draw_knobs(b)
  screen.update()
end

-------------------------------------------------------------------------------
-- input

function enc(n, d)
  if held3 then
    params:delta(hh.switches[n].id, d)
    return
  end
  if n == 1 then
    page = util.clamp(page + d, 1, #PAGES)
    local now = util.time()
    for _, i in ipairs(PAGES[page]) do touched[i] = now end
  else
    local ctl = PAGES[page][n - 1]
    params:delta(hh.panel[ctl].id, d)
    touched[ctl] = util.time()
  end
end

function key(n, z)
  if n == 3 then
    held3 = z == 1
  elseif n == 2 and z == 1 then
    params:set('householder_bypass', bypassed() and 0 or 1)
  end
end

-------------------------------------------------------------------------------
-- lifecycle

local function start_polls()
  local sinks = {
    hh_line1 = function(v) vis[1] = v end,
    hh_line2 = function(v) vis[2] = v end,
    hh_line3 = function(v) vis[3] = v end,
    hh_wet = function(v) vis.wet = v end,
  }
  for name, fn in pairs(sinks) do
    local p = poll.set(name, fn)
    if p then
      p.time = 1 / FPS
      p:start()
      table.insert(polls, p)
    else
      print('householder: missing poll ' .. name)
    end
  end
end

function init()
  for i = 1, HIST do hist[i] = 0 end
  for i = 1, 40 do cork[i] = { math.random(), math.random() } end
  -- floor and ceiling twice as likely as a side wall (they're wider)
  for i = 1, 90 do grain[i] = { math.random(), math.random(), ({ 1, 1, 2, 2, 3, 4 })[math.random(6)] } end

  session.track(hh.add_params)
  -- startup policy: restore the last session if there is one, else defaults; then apply once.
  -- bypass always starts off, so the script never loads silently bypassed
  session.read(session_file())
  params:set('householder_bypass', 0, true)
  params:bang()
  session_ready = true
  -- show the first page's values for a moment
  local now = util.time()
  touched[1], touched[2] = now, now

  start_polls()
  ui_clock = clock.run(function()
    while true do
      clock.sleep(1 / FPS)
      tick()
      redraw()
    end
  end)
end

function cleanup()
  -- params still exist here (core resets them after cleanup); SLEEP runs this too
  if session_ready then session.write(session_file()) end
  if ui_clock then clock.cancel(ui_clock); ui_clock = nil end
  for _, p in ipairs(polls) do p:stop() end
  polls = {}
  -- core doesn't reset the input monitor between scripts: hand it back
  hh.restore_monitor()
end

-- SYSTEM > MODS > HOUSEHOLDER: a small panel for the fx mod effect (lib/mod.lua).
-- E2 picks a control, E3 changes it, K2 goes back. (E1 belongs to the system menu.) It edits the
-- real fx_householder_* params, so PSETs and PMAP stay in step. It's still: the menu redraws only on
-- input, and the effect has no polls to animate from. The room is drawn like the script's.

local mods = require 'core/mods'
local HH = require(mods.this_name .. '/lib/householder_engine') -- the folder name, as lib/mod.lua

-- what the effect's controls are called on the panel, in E2 order. The six knobs, then the
-- three toggles; the slot first.
local ITEMS = {
  { id = 'fx_householder_slot', label = 'SLOT' },
  { id = 'fx_householder_size', label = 'SIZE', knob = 1 },
  { id = 'fx_householder_ratio', label = 'RATIO', knob = 2 },
  { id = 'fx_householder_decay', label = 'DECAY', knob = 3 },
  { id = 'fx_householder_tone', label = 'TONE', knob = 4 },
  -- the slot's dry/wet: v1 frameworks (our add_slot) and the vehka/fx rack name it differently
  { ids = { 'fx_householder_slot_drywet', 'fx_householder_mix' }, label = 'MIX', knob = 5 },
  { id = 'fx_householder_volume', label = 'VOLUME', knob = 6 },
  { id = 'fx_householder_depth', label = 'MOD DEPTH', switch = 1 },
  { id = 'fx_householder_modtype', label = 'MOD TYPE', switch = 2 },
  { id = 'fx_householder_hicut', label = 'HI CUT', switch = 3 },
}
local MIX = 6
local KNOB_Y = 57
local VX, VY, ROOM_L, ROOM_R, ROOM_T, ROOM_B = 64, 25, 14, 114, 12, 38
local DEPTH_K, FAN = 9, 40                  -- as the script's screen (its FAN is 50 on a wider room)
local LOG_SPAN = math.log(0.3 / 0.0015)     -- depth: 1.5 ms at the listener, 300 ms the farthest
-- fixed cork stipple (a small LCG, so it doesn't change between redraws): depth, across, surface
local GRAIN = {}
do
  local seed = 7
  local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
  for i = 1, 60 do GRAIN[i] = { rnd(), rnd(), ({ 1, 1, 2, 2, 3, 4 })[math.floor(rnd() * 6) + 1] } end
end

local function circle(x, y, r)
  -- cairo joins the pen's last position to the arc: start the pen on the circle
  screen.move(x + r, y)
  screen.circle(x, y, r)
end

-- unavailable: nil when the effect can run, else the reason, shown instead of the panel
return function(unavailable)
  local sel = 2 -- start on SIZE: the slot is a deliberate choice

  -- the param id of an item, for items whose id depends on the fx framework
  local function pid(item)
    if item.id then return item.id end
    for _, id in ipairs(item.ids) do
      if params.lookup[id] then return id end
    end
    return item.ids[1]
  end

  local function ready()
    return unavailable == nil and params.lookup['fx_householder_slot'] ~= nil and params.lookup[pid(ITEMS[MIX])] ~= nil
  end
  local function raw(id) return params:get_raw(id) end
  local function is_insert() return params:get('fx_householder_slot') == 4 end

  local function message(lines)
    screen.level(15)
    screen.move(64, 12)
    screen.text_center('HOUSEHOLDER')
    screen.level(5)
    for i, l in ipairs(lines) do
      screen.move(64, 26 + i * 10)
      screen.text_center(l)
    end
  end

  -- a still room between the header and the value, drawn like the script's: one wall per line
  -- (SIZE sets how far, RATIO fans lines 2 and 3 out), DECAY as a trail of echoes (and doubled walls
  -- once it sings), TONE as the surfaces
  local function plane(p, dx)
    local s = 1 / (1 + DEPTH_K * p)
    return VX + dx + (ROOM_L - VX) * s, VY + (ROOM_T - VY) * s, VX + dx + (ROOM_R - VX) * s, VY + (ROOM_B - VY) * s
  end
  local function rect_path(x0, y0, x1, y1)
    screen.move(x0, y0); screen.line(x1, y0); screen.line(x1, y1); screen.line(x0, y1); screen.close()
  end

  local function draw_room()
    local on = params:get('fx_householder_slot') ~= 1
    local d = HH.delays(params:get('fx_householder_size') / 1000, params:get('fx_householder_ratio'))
    local depths = {}
    for i = 1, 3 do depths[i] = util.clamp(math.log(d[i] / 0.0015) / LOG_SPAN, 0, 1) end
    local dx = { 0, (depths[2] - depths[1]) * -FAN, (depths[3] - depths[1]) * FAN }
    local far = 1
    for i = 2, 3 do if depths[i] > depths[far] then far = i end end
    local deep, ddx = depths[far], dx[far]
    local bx0, by0, bx1, by1 = plane(deep, ddx)
    local decay, tone = params:get('fx_householder_decay'), params:get('fx_householder_tone')
    local ring, sing = util.clamp(decay / 0.8, 0, 1), util.clamp((decay - 0.8) / 0.2, 0, 1)

    screen.level(on and 3 or 1)
    screen.move(ROOM_L, ROOM_T); screen.line(bx0, by0)
    screen.move(ROOM_R, ROOM_T); screen.line(bx1, by0)
    screen.move(ROOM_R, ROOM_B); screen.line(bx1, by1)
    screen.move(ROOM_L, ROOM_B); screen.line(bx0, by1)
    screen.stroke()

    -- TONE: tile seams on floor and ceiling, or cork on every surface, or bare around noon
    if deep > 0.02 then
      screen.level(1)
      if tone > 0.55 then
        local n = 1 + math.floor((tone - 0.55) / 0.45 * 4 + 0.5)
        for i = 1, n do
          local u = i / (n + 1)
          local fx = ROOM_L + (ROOM_R - ROOM_L) * u
          screen.move(fx, ROOM_B); screen.line(bx0 + (bx1 - bx0) * u, by1)
          screen.move(fx, ROOM_T); screen.line(bx0 + (bx1 - bx0) * u, by0)
        end
        screen.stroke()
      elseif tone < 0.45 then
        local sd = 1 / (1 + DEPTH_K * deep)
        for i = 1, math.floor((0.45 - tone) / 0.45 * #GRAIN) do
          local g = GRAIN[i]
          local q = (1 / (1 - g[1] * (1 - sd)) - 1) / DEPTH_K
          local x0, y0, x1, y1 = plane(q, ddx * q / deep)
          local x, y
          if g[3] == 1 then x, y = x0 + (x1 - x0) * g[2], y1
          elseif g[3] == 2 then x, y = x0 + (x1 - x0) * g[2], y0
          elseif g[3] == 3 then x, y = x0, y0 + (y1 - y0) * g[2]
          else x, y = x1, y0 + (y1 - y0) * g[2] end
          screen.pixel(math.floor(x), math.floor(y))
        end
        screen.fill()
      end
    end

    -- the back wall, as the script's: a tile grid when bright, cork when dark
    local w, h = bx1 - bx0, by1 - by0
    if w >= 6 and h >= 4 then
      screen.level(2)
      if tone > 0.6 then
        local n = 2 + math.floor((tone - 0.6) * 10)
        for i = 1, n do
          local x = math.floor(bx0 + w * i / (n + 1)) + 0.5
          screen.move(x, by0 + 1); screen.line(x, by1 - 1)
          local y = math.floor(by0 + h * i / (n + 1)) + 0.5
          screen.move(bx0 + 1, y); screen.line(bx1 - 1, y)
        end
        screen.stroke()
      elseif tone < 0.4 then
        for i = 1, math.floor((0.4 - tone) / 0.4 * #GRAIN) do
          local g = GRAIN[i]
          screen.pixel(math.floor(bx0 + 1 + g[1] * (w - 2)), math.floor(by0 + 1 + g[2] * (h - 2)))
        end
        screen.fill()
      end
    end

    -- DECAY: echoes between the listener and the far wall, more and longer-lived as it rises
    -- (none at 0: a single reflection is just the walls)
    local echoes = math.floor(ring * 5 + 0.5)
    for k = 1, echoes do
      local f = k / (echoes + 1)
      screen.level(on and util.clamp(math.floor(1 + f * (2 + tone * 3)), 1, 15) or 1)
      rect_path(plane(deep * f, ddx * f))
      screen.stroke()
    end

    -- the three walls, far to near; doubled (a hum) when it sings
    local order = { 1, 2, 3 }
    table.sort(order, function(a, c) return depths[a] > depths[c] end)
    for _, i in ipairs(order) do
      if sing > 0 then
        screen.level(on and util.clamp(math.floor(2 + sing * 4), 1, 15) or 1)
        rect_path(plane(depths[i], dx[i] + 1 + math.floor(sing)))
        screen.stroke()
      end
      screen.level(on and (i == 1 and 10 or 7) or 3)
      rect_path(plane(depths[i], dx[i]))
      screen.stroke()
    end

    -- the chair at the front: the listener
    local x, y = VX, ROOM_B - 3
    screen.level(on and 5 or 2)
    screen.move(x - 3, y + 0.5); screen.line(x + 2, y + 0.5)
    screen.move(x - 2.5, y); screen.line(x - 2.5, y + 3)
    screen.move(x + 1.5, y); screen.line(x + 1.5, y + 3)
    screen.move(x + 1.5, y); screen.line(x + 1.5, y - 5)
    screen.stroke()
  end

  local function draw_knobs()
    for _, item in ipairs(ITEMS) do
      if item.knob then
        local x = 11 + (item.knob - 1) * 21
        local on = ITEMS[sel] == item
        local dim = item.knob == 5 and not is_insert()
        local a = math.pi * 0.75 + raw(pid(item)) * math.pi * 1.5
        screen.level(on and 12 or (dim and 1 or 3))
        circle(x, KNOB_Y, 4)
        screen.stroke()
        screen.level(on and 15 or (dim and 2 or 5))
        screen.move(x, KNOB_Y)
        screen.line(x + math.cos(a) * 4, KNOB_Y + math.sin(a) * 4)
        screen.stroke()
      end
    end
  end

  local function draw_panel()
    -- header: name, and the slot (bright when it's in use or selected)
    screen.level(4)
    screen.move(1, 7)
    screen.text('HOUSEHOLDER')
    local slot = params:string('fx_householder_slot')
    screen.level(sel == 1 and 15 or (params:get('fx_householder_slot') ~= 1 and 8 or 3))
    screen.move(127, 7)
    screen.text_right(slot)
    if sel == 1 then
      screen.move(127 - screen.text_extents(slot), 9)
      screen.line(127, 9)
      screen.stroke()
    end
    draw_room()
    -- the selected control, large enough to read at a glance
    local item = ITEMS[sel]
    local value = params:string(pid(item))
    if sel == MIX and not is_insert() then value = 'insert only' end
    screen.level(6)
    screen.move(1, 47)
    screen.text(item.label)
    screen.level(15)
    screen.move(127, 47)
    screen.text_right(value)
    draw_knobs()
  end

  local menu = {}

  function menu.init() end
  function menu.deinit() end

  function menu.key(n, z)
    if n == 2 and z == 1 then mods.menu.exit() end
  end

  function menu.enc(n, d)
    if not ready() then return end
    if n == 2 then
      sel = util.clamp(sel + d, 1, #ITEMS)
    elseif n == 3 then
      params:delta(pid(ITEMS[sel]), d)
    end
    mods.menu.redraw()
  end

  function menu.redraw()
    screen.clear()
    screen.aa(0)
    screen.line_width(1)
    if unavailable then
      message(unavailable)
    elseif not ready() then
      message({ 'no script running:', 'load one to use the effect' })
    else
      draw_panel()
    end
    screen.update()
  end

  return menu
end

-- SYSTEM > MODS > HOUSEHOLDER: a small panel for the fx mod effect (lib/mod.lua).
-- E2 picks a control, E3 changes it, K2 goes back. (E1 belongs to the system menu.) It edits the
-- real fx_householder_* params, so PSETs and PMAP stay in step. It's static: the menu redraws
-- only on input, and the effect has no polls to animate from.

local mods = require 'core/mods'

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
local VX, VY, ROOM_T, ROOM_B = 64, 26, 12, 38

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

  -- a still room between the header and the value: the back wall is as far as SIZE
  local function draw_room()
    local on = params:get('fx_householder_slot') ~= 1
    local s = 1 / (1 + 6 * raw('fx_householder_size'))
    local x0, x1 = VX - 50 * s, VX + 50 * s
    local y0, y1 = VY - (VY - ROOM_T) * s, VY + (ROOM_B - VY) * s
    screen.level(on and 3 or 1)
    screen.move(14, ROOM_T); screen.line(x0, y0)
    screen.move(114, ROOM_T); screen.line(x1, y0)
    screen.move(114, ROOM_B); screen.line(x1, y1)
    screen.move(14, ROOM_B); screen.line(x0, y1)
    screen.stroke()
    screen.level(on and 10 or 3)
    screen.rect(x0, y0, x1 - x0, y1 - y0)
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

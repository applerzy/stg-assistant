-- Night Raid (Takumi / Taito G-NET, PS1 R3000A)
local folder = debug.getinfo(1, 'S').source:sub(2):match('^(.*)[/\\]')
local file = assert(io.open(assert(os.getenv('STG_OPTIONS')), 'rb'))
local opt = require('json').parse(file:read('*a'))
file:close()

local machine = manager.machine
local cpu = machine.devices[':maincpu']
local mem = cpu.spaces.program
local curpc = cpu.state.CURPC or cpu.state.PC
local screen = machine.screens[':screen']
local draw = dofile(folder .. '/hitpoint_style.lua')

local buttons = {}
for idx, tag in ipairs({ ':P1', ':P2' }) do
 local port = machine.ioport.ports[tag]
 if port then
  for _, f in pairs(port.fields) do
   if f.mask == 0x40 then buttons[idx - 1] = f end
  end
 end
end

local stats = { small_writes = 0, attempts = 0, consumed = 0, rejected = 0 }
local report = { stats = stats, points = {}, players = {} }
_G.stg_nightrai = report

local frame = 0
local p_obj = { [0] = 0, [1] = 0 }
local p_taps = { [0] = {}, [1] = {} }
local pending = {} -- [idx] = { frame = frame, obj = obj }
local release = {} -- [idx] = true
local queued = {}  -- [idx] = { x, y }
local prior1 = {}  -- [idx] = { x, y }
local prior2 = {}  -- [idx] = { x, y }

-- Visual ship sprite (32x32 at x140-16, y144-16) has fuselage symmetry center at (x140 - 2, y144 - 3).
local CORE_DX = -0x2000 -- -2.0px in 20.12 fixed point
local CORE_DY = -0x3000 -- -3.0px in 20.12 fixed point
local CORE_HALF = 0x1800 -- 1.5px -> 3x3 pixel core
local CORE_SIZE = 0x3000 -- 3.0px

local function valid_ptr(a)
 return a >= 0x80010000 and a < 0x803fff00 and (a & 3) == 0
end

local function get_managers()
 local sm = mem:read_u32(0x1f8001a8)
 local gm = mem:read_u32(0x1f8001a4)
 if not valid_ptr(sm) or not valid_ptr(gm) then return 0, 0 end
 return sm, gm
end

local function is_playing(gm)
 return gm ~= 0 and mem:read_u32(gm + 0x9c) == 6
end

local function detach(idx)
 for _, t in ipairs(p_taps[idx]) do t:remove() end
 p_taps[idx] = {}
 p_obj[idx] = 0
 if pending[idx] then
  pending[idx] = nil
  release[idx] = true
 end
end

local function attach(idx, obj)
 detach(idx)
 if not valid_ptr(obj) then return end
 -- Verify vtable is Player class (0x80014464)
 if mem:read_u32(obj) ~= 0x80014464 then return end
 p_obj[idx] = obj
 local ts = p_taps[idx]

 -- 1. Small 3x3 damage hitbox (0x800434a8..0x800434cc) ONLY when normal vulnerable (0x1B8 == 0).
 --    Leaves Hug absorb box (0x800434d8..34fc) and 48x32 item pickup box (0x168..0x177) untouched.
 if opt.small then
  ts[#ts + 1] = mem:install_write_tap(obj + 0x158, obj + 0x167, 'NightRaid small hitbox P' .. (idx + 1), function(a, v)
   local pc = curpc.value
   if pc == 0x800434a8 or pc == 0x800434b0 then
    stats.small_writes = stats.small_writes + 1
    return CORE_SIZE
   elseif pc == 0x800434c4 then
    local sx = mem:read_i32(obj + 0x140)
    return (sx + CORE_DX - CORE_HALF) & 0xffffffff
   elseif pc == 0x800434cc then
    local sy = mem:read_i32(obj + 0x144)
    return (sy + CORE_DY - CORE_HALF) & 0xffffffff
   end
   return nil
  end)
 end

 -- 2. Native auto-bomb at unified lethal collision entry 0x80045E00 (Player::OnCollision, after a1==0 check).
 if opt.auto then
  ts[#ts + 1] = mem:install_read_tap(obj + 0x1b0, obj + 0x1b3, 'NightRaid lethal hit P' .. (idx + 1), function(_, v)
   if curpc.value ~= 0x80045e00 or v ~= 0 then return nil end
   if mem:read_u32(obj + 0x1b8) == 1 or mem:read_u32(obj + 0x1bc) ~= 0 then return nil end -- already immune/dead
   if pending[idx] then return 1 end
   local _, gm = get_managers()
   if not is_playing(gm) then return nil end
   local bombs = mem:read_i32(gm + 0x44 + idx * 0x18)
   if bombs <= 0 then return nil end
   if mem:read_u32(gm + 0x2c) ~= 0 then return nil end -- native bomb lock
   if mem:read_u32(obj + 0x19c) ~= 0 then return nil end -- native bomb already active
   if mem:read_u32(obj + 0x178) ~= 0 then return nil end -- not in normal controllable state
   pending[idx] = { frame = frame, obj = obj }
   stats.attempts = stats.attempts + 1
   return 1 -- suppress death while native Button C launches real bomb
  end)

  -- Confirm real native bomb launch at 0x80046A74 (right before 0x80054EF8 decrements gm+0x44)
  ts[#ts + 1] = mem:install_write_tap(obj + 0x19c, obj + 0x19f, 'NightRaid native bomb confirm P' .. (idx + 1), function(_, v)
   if pending[idx] and curpc.value == 0x80046a74 and v ~= 0 then
    pending[idx] = nil
    release[idx] = true
    stats.consumed = stats.consumed + 1
   end
   return nil
  end)
 end
end

-- Helper to release/press Button C cleanly
local function update_buttons()
 for idx in pairs(release) do
  if buttons[idx] then buttons[idx]:clear_value() end
  release[idx] = nil
 end
 for idx, pend in pairs(pending) do
  local age = frame - pend.frame
  if pend.obj ~= p_obj[idx] or p_obj[idx] == 0 then
   pending[idx] = nil
   release[idx] = true
  elseif age >= 5 then
   -- Native bomb rejected/unavailable: never fake-save; replay native death state!
   pending[idx] = nil
   release[idx] = true
   stats.rejected = stats.rejected + 1
   if mem:read_u32(pend.obj + 0x1bc) == 0 and mem:read_u32(pend.obj + 0x1b0) == 0 then
    mem:write_u32(pend.obj + 0x1bc, 1)
    mem:write_u32(pend.obj + 0x178, 4)
   end
  else
   if buttons[idx] then
    -- Frame age==0 releases C first (in case player was holding C) so age==1..3 guarantees a rising edge!
    buttons[idx]:set_value((age >= 1 and age <= 3) and 1 or 0)
   end
  end
 end
end

emu.register_frame_done(function()
 frame = frame + 1
 local sm, gm = get_managers()
 local playing = is_playing(gm)

 if playing then
  for idx = 0, 1 do
   local cur = mem:read_u32(sm + 0x2c + idx * 4)
   if cur ~= p_obj[idx] then attach(idx, cur) end
  end
 else
  for idx = 0, 1 do
   if p_obj[idx] ~= 0 then detach(idx) end
  end
 end

 update_buttons()

 report.players = { [0] = p_obj[0], [1] = p_obj[1] }
 report.points = {}

 for idx = 0, 1 do
  local obj = p_obj[idx]
  local cur_pt = nil
  if playing and obj ~= 0 and mem:read_u32(obj + 0x1bc) == 0 then
   local x = (mem:read_i32(obj + 0x140) >> 12) - 2
   local y = (mem:read_i32(obj + 0x144) >> 12) - 3
   if x >= 0 and x < screen.width and y >= 0 and y < screen.height then
    cur_pt = { x = x, y = y }
   end
  end
  -- PS1 GPU double-buffered display pipeline has 2-frame visual lag:
  local show_pt = prior2[idx] or prior1[idx] or cur_pt
  prior2[idx] = prior1[idx]
  prior1[idx] = cur_pt
  if playing and obj ~= 0 and mem:read_u32(obj + 0x1bc) == 0 and show_pt then
   report.points[idx] = show_pt
   if opt.dot then draw(screen, show_pt.x, show_pt.y, idx) end
  end
 end
end)

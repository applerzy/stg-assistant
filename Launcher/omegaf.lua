-- Omega Fighter (UPL, Z80, ninjakd2 hardware)
local folder = debug.getinfo(1, 'S').source:sub(2):match('^(.*)[/\\]')
local file = assert(io.open(assert(os.getenv('STG_OPTIONS')), 'rb'))
local opt = require('json').parse(file:read('*a'))
file:close()

local machine = manager.machine
local cpu = machine.devices[':maincpu']
local mem = cpu.spaces.program
local curpc = cpu.state.CURPC or cpu.state.PC
local screen = machine.screens[':screen']
local flipx = emu.item(machine.devices[':'].items['0/m_flip_screen_x'])
local flipy = emu.item(machine.devices[':'].items['0/m_flip_screen_y'])
local draw = dofile(folder .. '/hitpoint_style.lua')

local taps = {}
local stats = { small_graze = 0, small_hit = 0, attempts = 0, consumed = 0, rejected = 0, layer = 0 }
local report = { taps = taps, stats = stats, points = {} }
_G.stg_omegaf = report

local PLAYERS = {
 [0x4a] = { idx = 0, slot = 0x4a, status = 0xf7a8, stock = 0xf7ad, edge = 0xf6c6 },
 [0x4d] = { idx = 1, slot = 0x4d, status = 0xf7b8, stock = 0xf7bd, edge = 0xf6ca },
}
local PLAYER_BY_IDX = { [0] = PLAYERS[0x4a], [1] = PLAYERS[0x4d] }

local frame = 0
local pending = {} -- [idx] = { frame = frame, bit = 0 or 1, slot = wing_slot }
local rendered = {} -- [idx] = { x = dx, y = dy, px = px, py = py }

local function playing()
 local st = mem:read_u8(0xf7a0) & 0x7f
 return st == 4 or st == 5
end

local function rd16s(hi_page, slot)
 local v = mem:read_u8((hi_page - 1) * 256 + slot) | (mem:read_u8(hi_page * 256 + slot) << 8)
 if v >= 0x8000 then v = v - 0x10000 end
 return v
end

local function rd16u(hi_page, slot)
 return mem:read_u8((hi_page - 1) * 256 + slot) | (mem:read_u8(hi_page * 256 + slot) << 8)
end

local function find_destroy_bit(p)
 local flags = mem:read_u8(p.stock) & 3
 if (flags & 1) ~= 0 and mem:read_u8(0xe200 + p.slot - 2) == 0x07 then return 0 end
 if (flags & 2) ~= 0 and mem:read_u8(0xe200 + p.slot - 1) == 0x07 then return 1 end
 return nil
end

-- 1. Small 3x3 hitbox on player main ships (0x4A = P1, 0x4D = P2) ONLY.
--    Leaves wing pods (0x48, 0x49, 0x4B, 0x4C), non-lethal enemy types, and item pickups (0x4F4A) native.
if opt.small then
 local function check_core(is_enemy)
  if (cpu.state.AF.value & 0x40) == 0 then return nil end -- native already missed (Z=0)
  if not playing() then return nil end
  local pl = 0x4e - (cpu.state.BC2.value & 0xff)
  if pl ~= 0x4a and pl ~= 0x4d then return nil end
  local ol = cpu.state.HL.value & 0xff
  if is_enemy then
   local et = mem:read_u8(0xf700 + ol) & 0x3f
   if et == 0 or (et >= 0x10 and et < 0x20) then return nil end -- non-lethal
  end
  local px, py = rd16u(0xe4, pl), rd16u(0xe7, pl)
  local ox, oy = rd16u(0xe4, ol), rd16u(0xe7, ol)
  local dx = (ox - px + 0x18) & 0xffff
  local dy = (oy - py + 0x18) & 0xffff
  if dx >= 0x30 or dy >= 0x30 then
   stats.small_graze = stats.small_graze + 1
   return 0xc3 -- jp $41D3 / jp $4234 (skip hit, continue loop)
  end
  stats.small_hit = stats.small_hit + 1
  return nil
 end

 taps[#taps + 1] = mem:install_read_tap(0x41c5, 0x41c5, 'OmegaF small enemy box', function()
  if curpc.value == 0x41c5 then return check_core(true) end
 end)
 taps[#taps + 1] = mem:install_read_tap(0x4226, 0x4226, 'OmegaF small bullet box', function()
  if curpc.value == 0x4226 then return check_core(false) end
 end)
end

-- 2. Native auto-DESTROY (0x07 item) on lethal hit at unified death entry 0x4420.
--    Never fakes invincibility or fake consumption; triggers real Button B -> 0x3190 -> 0x35F8 -> 0x4296.
if opt.auto then
 taps[#taps + 1] = mem:install_read_tap(0x4420, 0x4420, 'OmegaF lethal hit intercept', function()
  if curpc.value ~= 0x4420 or not playing() then return nil end
  local pl = cpu.state.HL.value & 0xff
  local p = PLAYERS[pl]
  if not p then return nil end
  if pending[p.idx] then return 0xc9 end -- already queued this/last frame
  local bit = find_destroy_bit(p)
  if not bit then return nil end -- no DESTROY item (empty or SLOW-only) -> die natively!
  pending[p.idx] = { frame = frame, bit = bit, slot = pl - (bit == 0 and 2 or 1) }
  stats.attempts = stats.attempts + 1
  return 0xc9 -- ret (defer to native 0x3190 DESTROY)
 end)

 -- Inject native Button B edge bit (0x20) ONLY for 0x3177: call $1773 when pending.
 local function edge_tap(idx)
  return function(_, v)
   local pend = pending[idx]
   if not pend then return nil end
   local pc = curpc.value
   if (idx == 0 and pc == 0x1778) or (idx == 1 and pc == 0x177c) then
    local ret_addr = mem:read_u16(cpu.state.SP.value)
    if ret_addr == 0x317a then return v | 0x20 end
   end
   return nil
  end
 end
 taps[#taps + 1] = mem:install_read_tap(0xf6c6, 0xf6c6, 'OmegaF P1 auto-destroy button', edge_tap(0))
 taps[#taps + 1] = mem:install_read_tap(0xf6ca, 0xf6ca, 'OmegaF P2 auto-destroy button', edge_tap(1))

 -- If player holds SLOW in bit 0 and DESTROY in bit 1, hide bit 0 during 0x35ED so 0x3190/0x35F8
 -- natively select & consume bit 1 (DESTROY) while leaving bit 0 (SLOW) intact.
 local function stock_tap(idx)
  return function(_, v)
   local pend = pending[idx]
   if pend and pend.bit == 1 and curpc.value == 0x35f0 then
    return v & ~1
   end
   return nil
  end
 end
 taps[#taps + 1] = mem:install_read_tap(0xf7ad, 0xf7ad, 'OmegaF P1 destroy slot select', stock_tap(0))
 taps[#taps + 1] = mem:install_read_tap(0xf7bd, 0xf7bd, 'OmegaF P2 destroy slot select', stock_tap(1))

 -- Confirm native DESTROY execution at 0x31B1 (right after 0x35F8 consumed stock & 0x2EB3 cleared pod, entering 0x4296).
 taps[#taps + 1] = mem:install_read_tap(0x31b1, 0x31b1, 'OmegaF native destroy confirm', function()
  if curpc.value ~= 0x31b1 then return nil end
  local idx = mem:read_u8(0xf7a1) & 1
  if pending[idx] then
   pending[idx] = nil
   stats.consumed = stats.consumed + 1
  end
  return nil
 end)
end

-- 3. Snapshot exact rendered ship coords right when 0x0330 sprite uploader finishes (0x03CF).
--    Also note: 0x0330 uploads slots 0x08..0x67 in order, so enemy bullets (0x50..0x67) natively
--    sit at higher sprite RAM addresses than player ships (0x4A/0x4D) and draw in front.
taps[#taps + 1] = mem:install_read_tap(0x03cf, 0x03cf, 'OmegaF sprite upload sync', function()
 if curpc.value ~= 0x03cf then return nil end
 rendered = {}
 if not playing() then return nil end
 local fx = flipx:read(0)
 local fy = flipy:read(0)
 local flipped = (fx ~= 0 and fx ~= false) or (fy ~= 0 and fy ~= false)
 for idx = 0, 1 do
  local p = PLAYER_BY_IDX[idx]
  if mem:read_u8(p.status) > 0 and mem:read_u8(0xf600 + p.slot) ~= 0 then
   local px = math.floor(rd16s(0xe4, p.slot) / 16)
   local py = math.floor(rd16s(0xe7, p.slot) / 16)
   local dx = py - 0.5
   local dy = px - 32.5
   if flipped then
    dx = 255 - dx
    dy = 191 - dy
   end
   if dx >= 0 and dx < screen.width and dy >= 0 and dy < screen.height then
    rendered[idx] = { x = dx, y = dy, px = px, py = py, flipped = flipped }
   end
  end
 end
 return nil
end)

emu.register_frame_done(function()
 frame = frame + 1
 -- Expire unfulfilled pending auto-destroy if native 0x3190 didn't accept within 2 frames.
 for idx = 0, 1 do
  local pend = pending[idx]
  if pend and frame - pend.frame >= 2 then
   pending[idx] = nil
   stats.rejected = stats.rejected + 1
  end
 end
 report.points = rendered
 if opt.dot and playing() then
  for idx = 0, 1 do
   local pt = rendered[idx]
   if pt then draw(screen, pt.x, pt.y, 0) end
  end
 end
end)

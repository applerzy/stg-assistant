-- Vimana (world). Its two ships and bomb inventories remain in fixed records.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local config=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(config:read('*a'));config:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local pc=cpu.state.CURPC or cpu.state.PC
local mem=cpu.spaces.program
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local order=dofile(folder..'/toaplan_sprite_order.lua')
local fcu=machine.devices[':fcu'] or machine.devices[':']
local buffer=emu.item(assert(fcu.items['0/m_buffered_spriteram']))
local sizes=emu.item(assert(fcu.items['0/m_buffered_spritesizeram']))
local flip=emu.item(assert(fcu.items['0/m_flipscreen'] or fcu.items['0/m_fcu_flipscreen']))
local planes={0x4803e6,0x480436}
local stock={0x4803cc,0x4803e0}
local bomb_flags=0x480004
local bomb_clear_timer=0x4803ae
local frame,taps,pending=0,{},{}
local stats={small=0,attempts=0,consumed=0,layer=0}
local report={taps=taps,stats=stats}
_G.stg_vimana=report

local function playing() return mem:read_u8(0x480143)&0x80==0 end
local player_extents={[0x19052]=true,[0x1905a]=true,[0x19068]=true,[0x19070]=true}
local incoming_pools={[0x481ac6]=true,[0x481286]=true}
local enemy_contact={[0x18e0a]=true,[0x18f74]=true}
local enemy_shot={[0x18dd4]=true,[0x18f3e]=true}
for id,plane in ipairs(planes) do
 if opt.small then
  taps[#taps+1]=mem:install_read_tap(plane+0x12,plane+0x19,'Vimana received collision extents',function(_,value,mask)
   if mask==0xffff and player_extents[pc.value] and playing()
      and incoming_pools[cpu.state.A1.value] then
    stats.small=stats.small+1
    return math.min(value,0x100)
   end
  end)
 end
 taps[#taps+1]=mem:install_write_tap(plane+0xe,plane+0xf,'Vimana received collision',function(_,value,mask)
  if mask&0xff00==0 or value&0xc000~=0xc000 then return end
  local contact=enemy_contact[pc.value]
  if not (contact or enemy_shot[pc.value]) or not playing() then return end
  -- Both players share the native bullet-clear timer after either kind of bomb.
  if contact and mem:read_u16(bomb_clear_timer)~=0 then return value&0xbfff end
  if not opt.auto then return end
  if pending[id] then return value&0xbfff end
  if mem:read_u16(stock[id])==0 or mem:read_u8(bomb_flags)&0x0c~=0 then return end
  pending[id]=frame
  stats.attempts=stats.attempts+1
  return value&0xbfff
 end)
 if opt.auto then
  taps[#taps+1]=mem:install_read_tap(stock[id]+2,stock[id]+3,'Vimana native bomb button',function(_,value,mask)
   if mask&0x00ff~=0 and pc.value==0x3a34 and pending[id] then return value|0x20 end
  end)
  taps[#taps+1]=mem:install_write_tap(stock[id],stock[id]+1,'Vimana native bomb debit',function()
   if pc.value==0x3a46 and pending[id] then
    pending[id]=nil
    stats.consumed=stats.consumed+1
   end
  end)
 end
end

local function live(slot) return buffer:read(slot)&0x8000==0 and buffer:read(slot+1)~=0 end
local function sample(plane)
 local slot=mem:read_u16(plane)+4
 if slot<4 or slot+3>=buffer.count or not live(slot) or buffer:read(slot+1)>>12~=0xb then return end
 local flags=mem:read_u16(plane+0xe)
 if flags&0xc000~=0x8000 then return end
 local attr=buffer:read(slot+1)
 local size=sizes:read((attr>>6)&63)
 local x,y=buffer:read(slot+2)>>7,buffer:read(slot+3)>>7
 if x>=384 then x=x-512 end
 if y>=384 then y=y-512 end
 x=x+(size&15)*4;y=y+((size>>4)&15)*4
 local flipped=flip:read(0)
 if flipped==true or flipped==1 then x=screen.width-x;y=screen.height-y end
 if x>=0 and x<screen.width and y>=0 and y<screen.height then return {x=x,y=y} end
end
local function projectiles()
 local enemy={}
 -- These FCU slots are reserved for the original 24 enemy projectiles.
 for slot=0x280,0x2dc,4 do
  if live(slot) then enemy[slot]=true end
 end
 if order(buffer,live,enemy) then stats.layer=stats.layer+1 end
end

local points={}
emu.register_frame_done(function()
 frame=frame+1
 for id,requested in pairs(pending) do
  if frame-requested>=2 then
   pending[id]=nil
   local address=planes[id]+0xe
   local flags=mem:read_u16(address)
   if playing() and flags&0xc000==0x8000 then mem:write_u16(address,flags|0x4000) end
  end
 end
 report.points=points
 for id,point in pairs(points) do draw(screen,point.x,point.y,id-1) end
 points={}
 if playing() and (opt.dot or opt.layer~=false) then
  coroutine.wrap(function()
   local delay=screen:time_until_pos(240)-0.0000001
   if delay<=0 or not emu.wait(delay) then return end
   if opt.dot then
    for id,plane in ipairs(planes) do points[id]=sample(plane) end
   end
   if opt.layer~=false then projectiles() end
  end)()
 end
end)


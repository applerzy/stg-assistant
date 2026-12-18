-- Final Star Force (US), Tecmo 68000 board.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem=cpu.spaces.program
local pc=cpu.state.CURPC or cpu.state.PC
local screen=machine.screens[':screen']
local buffer=emu.item(machine.devices[':spriteram'].items['0/m_buffered'])
local flip=emu.item(machine.devices[':'].items['0/m_flip_screen_x'])
local draw=dofile(folder..'/hitpoint_style.lua')
local taps,points,consumed={},{},{0,0}
local drawn={}
local slots={0xfc0//2,0xf70//2}
local active_mask={0x10,0x01}
local players={0x100066,0x100076}
local stats={geometry=0,layer=0}
_G.stg_fstarfrc={taps=taps,points=points,consumed=consumed,slots=slots,stats=stats}
local function grants_pickup(p,kind)
 if p==0x60a2 then return kind>=0x1e0 and kind<0x2e7 end
 return kind>=0x338 and kind<=0x33a
end

local function playing()
 return mem:read_u8(0x1015a8)==0 and mem:read_u8(0x101559)==0 and mem:read_u8(0x10004c)~=0
end

if opt.small then
 taps[#taps+1]=mem:install_read_tap(0x20000,0x2ffff,'Final Star Force received geometry',function(addr,v,mask)
  local p=pc.value
  if mask~=0xffff or p~=0x60a2 and p~=0x612a then return end
  local object=cpu.state.A1.value
  local kind=mem:read_u16(object+0x10)
  if grants_pickup(p,kind) then return end
  if not playing() then return end
  -- Keep the enemy's signed center and extent. Reduce only the player's
  -- contribution to the comparison, from (4,2) to (1,1).
  local horizontal=addr==cpu.state.A2.value+0x10
  local extent=v>>8
  if extent>=0x80 then extent=extent-0x100 end
  local native=extent+(horizontal and 4 or 2)
  if native<=1 then return end
  local adjusted=math.max(1,extent+1)-(horizontal and 4 or 2)
  stats.geometry=stats.geometry+1
  return (v&0xff)|((adjusted&0xff)<<8)
 end)
end

local pending,frame=nil,0
if opt.auto then
 taps[#taps+1]=mem:install_read_tap(0x100070,0x100081,'Final Star Force lethal contact',function(addr,v,mask)
  if pc.value~=0x6374 or mask~=0xffff or v~=0 or not playing() then return end
  local id=addr==0x100070 and 1 or addr==0x100080 and 2
  if not id then return end
  if pending then
   if pending.id==id then return 1 end
   return
  end
  local delta=(id-1)*16
  if mem:read_u16(0x101238+delta)==0 or mem:read_u16(0x101392)~=0 or mem:read_u16(0x100086+delta)>0x23
     or mem:read_u8(players[id]+3)&1==0 then return end
  pending={id=id,frame=frame}
  return 1
 end)
 taps[#taps+1]=mem:install_read_tap(0x100050,0x100061,'Final Star Force native B button',function(addr,v,mask)
  if pending and pc.value==0x11e18 and mask==0xff and addr==0x100050+(pending.id-1)*16 then return v&0xff00 end
 end)
 taps[#taps+1]=mem:install_write_tap(0x101238,0x101249,'Final Star Force actual bomb debit',function(addr)
  if pending and pc.value==0x11e64 and addr==0x101238+(pending.id-1)*16 then
   local id=pending.id
   consumed[id]=consumed[id]+1
   pending=nil
  end
 end)
end

local function sprite_origin(slot)
 local x,y=buffer:read(slot+4)&511,buffer:read(slot+3)&511
 if x>=256 then x=x-512 end
 if y>=256 then y=y-512 end
 return x,y
end
local function position(slot)
 local x,y=sprite_origin(slot)
 x,y=x+16,y+16
 if flip:read(0)~=0 then x,y=255-x,255-y end
 return x,y-16
end

local records,latched={},{}
local function enemy_sprite(slot)
 local item=latched[slot]
 return item and item[1]==buffer:read(slot+3) and item[2]==buffer:read(slot+4)
end

local function projectile_order()
 local rest,shots={},{}
 local function overlap(slot)
  local x,y=sprite_origin(slot)
  for _,body in ipairs(slots) do
   if buffer:read(body)&4~=0 and buffer:read(body+1)<0x80 then
    local bx,by=sprite_origin(body)
    local sz=buffer:read(slot+2)
    local width=8<<(sz&3)
    local height=8<<(sz>>2&3)
    if x-bx<32 and x-bx>-width and y-by<32 and y-by>-height then return true end
   end
  end
 end
 for slot=0,buffer.count-8,8 do
  local dest=buffer:read(slot)&4~=0 and enemy_sprite(slot) and overlap(slot) and shots or rest
  dest[#dest+1]=slot
 end
 if #shots==0 then return end
 -- The vblank callback consumes this buffer and then replaces it from native sprite RAM.
 local lanes={}
 for _,group in ipairs({rest,shots}) do
  for _,slot in ipairs(group) do
   for n=0,7 do lanes[#lanes+1]=buffer:read(slot+n) end
  end
 end
 for n,value in ipairs(lanes) do if buffer:read(n-1)~=value then buffer:write(n-1,value) end end
 stats.layer=stats.layer+#shots
end

if opt.layer~=false then
 taps[#taps+1]=mem:install_write_tap(0x13004e,0x130f4f,'Final Star Force enemy bullet sprite ownership',function(addr,v,mask)
  if pc.value~=0x9b9c or mask~=0xffff then return end
  local a=cpu.state.A1.value
  local kind=mem:read_u16(a+0x10)
  local slot=(addr-0x13000e)//2
  if mem:read_u8(a)==0xfe and not grants_pickup(0x612a,kind)
     and mem:read_u8(cpu.state.A2.value+0xd)>0 then
   records[slot]={mem:read_u16(addr-2),v}
  else
   records[slot]=nil
  end
 end)
end

emu.register_frame_done(function()
 frame=frame+1
 if pending and frame-pending.frame>=2 then
  local a=players[pending.id]+3
  if playing() and mem:read_u8(a)<0xe0 then
   local state=0x101232+(pending.id-1)*16
   mem:write_u8(a,0xe0)
   mem:write_u32(state,0)
   mem:write_u16(state+0xa,0)
  end
  pending=nil
 end
 for id,p in pairs(drawn) do draw(screen,p.x,p.y,id-1) end
 drawn=points
 points={}
 stg_fstarfrc.points=drawn
 if not playing() or not opt.dot and opt.layer==false then return end
 coroutine.wrap(function()
  local delay=screen:time_until_pos(240)-0.0000001
  if delay<=0 or not emu.wait(delay) then return end
  if opt.dot then
   for id,slot in ipairs(slots) do
    local tile=buffer:read(slot+1)
    if buffer:read(slot)&4~=0 and tile<0x80 and mem:read_u8(0x10004c)&active_mask[id]~=0 then
     local x,y=position(slot)
     if x>=0 and x<256 and y>=0 and y<224 then points[id]={x=x,y=y} end
    end
   end
  end
  if opt.layer~=false then
   projectile_order()
   latched,records=records,{}
  end
 end)()
end)

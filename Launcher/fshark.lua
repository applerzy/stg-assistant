-- Flying Shark (World). Both alternating players use the same native plane.
if _G.stg_fshark then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local json=require('json')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=json.parse(f:read('*a'));f:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem=cpu.spaces.program
local pc=cpu.state.CURPC or cpu.state.PC
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local video=machine.devices[':spriteram'] or machine.devices[':spriteram16']
local buffer=emu.item(assert(video.items['0/m_buffered']))
local plane=0x30496
local flags,bombs,bomb_request=plane+8,plane+0x3c,plane+0x1f
local taps,stats={}, {small=0,attempts=0,consumed=0,layer=0}
local frame,protection,pending,busy=0,0,false,false
_G.stg_fshark={taps=taps,stats=stats}

if opt.small then
 local extents={
  [0x1cf4]=0x100,[0x1cf8]=0x100,[0x1d24]=0x100,[0x1d28]=0x200,
  [0x2baa]=0x100,[0x2bc6]=0x100,[0x2bdc]=0x200,[0x2be8]=0x100,
 }
 taps[#taps+1]=mem:install_read_tap(plane+0x10,plane+0x17,'Flying Shark received body geometry',function(a,d)
  local extent=extents[pc.value]
  if extent then stats.small=stats.small+1;return math.min(d,extent) end
 end)
end

if opt.auto then
 taps[#taps+1]=mem:install_read_tap(flags,flags+1,'Flying Shark native bomb handoff',function(a,d,mask)
  if busy or pc.value~=0x4e30 or cpu.state.A6.value~=plane or mask&0xff00==0 then return end
  busy=true
  local value
  if pending then
   pending=false
   value=d|0x4000
  elseif d&0xa000==0x8000 and d&0x4000~=0 then
   if protection>frame then
    mem:write_u16(flags,d&0xbfff)
    value=d&0xbfff
   elseif mem:read_u16(bombs)>0 and mem:read_u16(plane+0x36)==0 and mem:read_u16(0x30efe)==0 then
    mem:write_u8(bomb_request,mem:read_u8(bomb_request)|0x10)
    stats.attempts=stats.attempts+1
    pending=true
    value=d&0xbfff
   end
  end
  busy=false
  return value
 end)
 taps[#taps+1]=mem:install_write_tap(bombs,bombs+1,'Flying Shark native bomb consumption',function()
  if not pending or pc.value~=0x4a9c then return end
  mem:write_u16(flags,mem:read_u16(flags)&0xbfff)
  pending=false
  protection=frame+28
  stats.consumed=stats.consumed+1
 end)
end

local function projectile_order()
 local guided={}
 for a=0x307f6,0x30ad6,0x20 do
  local slot=mem:read_u16(a+0x18)//2
  if slot%4==0 and slot>0 and slot+3<buffer.count and mem:read_u16(a+8)&0x8400==0x8000
      and buffer:read(slot+3)>>7~=0x100 then
   guided[slot]=true
  end
 end
 if not next(guided) then return end
 local normal,shots,slots={},{},{}
 local wrapped=false
 for slot=0,buffer.count-4,4 do
  local attr=buffer:read(slot+1)
  if attr&0x0c00~=0 and buffer:read(slot+3)>>7~=0x100 then
   local group=guided[slot] and shots or normal
   if group==normal and #shots>0 then wrapped=true end
   group[#group+1]=slot;slots[#slots+1]=slot
  end
 end
 if not wrapped then return end
 local changes={}
 local index=1
 for _,group in ipairs({normal,shots}) do
  for _,slot in ipairs(group) do
   local dst=slots[index]
   if dst~=slot then
    for lane=0,3 do
     local at=dst+lane
     changes[at]=buffer:read(slot+lane)
    end
   end
   index=index+1
  end
 end
 for at,value in pairs(changes) do
  local old=buffer:read(at)
  if old~=value then buffer:write(at,value) end
 end
 stats.layer=stats.layer+1
end

local point
local function player_point()
 if mem:read_u16(flags)&0xa000~=0x8000 then return end
 local first=mem:read_u16(plane+0x18)//2
 if first%4~=0 or first+15>=buffer.count or buffer:read(first+3)>>7==0x100 then return end
 local left,right,top,bottom=512,-512,512,-512
 for at=first,first+12,4 do
  local attr=buffer:read(at+1)
  local x=(buffer:read(at+2)>>7)-32
  if attr&0x100~=0 then x=x-14 end
  local y=(buffer:read(at+3)>>7)-16
  left,right,top,bottom=math.min(left,x),math.max(right,x),math.min(top,y),math.max(bottom,y)
 end
 local x=(left+right)//2+8-1
 local y=(top+bottom)//2+8
 if x>=0 and x<screen.width and y>=0 and y<screen.height then
  return {x=x,y=y}
 end
end

emu.register_frame_done(function()
 frame=frame+1
 _G.stg_fshark.point=point
 if point then draw(screen,point.x,point.y,0) end
 point=nil
 if opt.dot or opt.layer~=false then
  coroutine.wrap(function()
   local delay=screen:time_until_pos(240)-0.0000001
   if delay<=0 or not emu.wait(delay) then return end
   -- Read the native body slots for this display frame before the projectile
   -- pass can move them. Vblank refreshes the buffer after rendering.
   if opt.dot then point=player_point() end
   if opt.layer~=false then projectile_order() end
  end)()
 end
end)

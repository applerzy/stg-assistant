-- Tiger-Heli has one shared helicopter for upright and alternating play.
if _G.stg_tigerh then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local json=require('json')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=json.parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem=cpu.spaces.program
local pc=cpu.state.CURPC or cpu.state.PC
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local sprites=emu.item(machine.devices[':spriteram'].items['0/m_buffered'])
local flip=emu.item(machine.devices[':'].items['0/m_flip_screen_x'])
local body,stock,status,request=0xc24d,0xc221,0xc253,0xc26c
local taps,stats={},{contacts=0,attempts=0,consumed=0}
local frame,protected_until,pending,busy=0,0,nil,false
_G.stg_tigerh={taps=taps,stats=stats}

local function patch(address,before,after)
 for n=1,#before do
  assert(mem:read_u8(address+n-1)==before[n],string.format('Unexpected Tiger-Heli ROM at %04X',address+n-1))
 end
 for n,value in ipairs(after) do mem:write_direct_u8(address+n-1,value) end
end

if opt.small or opt.auto then
 -- The two side-bomb tests set independent damage flags. Jump to the intact
 -- pickup path, then let the helicopter keep its own enemy-projectile test.
 patch(0x185c,{0x3a,0x4f,0xc2},{0xc3,0xb8,0x18})
 -- These extra collision calls belong to the left and right helper craft.
 patch(0x18f5,{0x3a},{0xc9})
end

if opt.small then
 -- Recompute the box for received projectiles after the native pickup checks.
 patch(0x18f2,{0xcd,0x45,0x19},{0xcd,0x1d,0x19})
 local extents={[0x1922]=2,[0x192a]=1,[0x1935]=1,[0x193d]=1}
 taps[#taps+1]=mem:install_read_tap(body+0x0b,body+0x0e,'Tiger-Heli received core',function()
  local extent=extents[pc.value]
  if extent and cpu.state.IX.value==body and mem:read_u16(cpu.state.SP.value)==0x18f5 then
   return extent
  end
 end)
end

if opt.auto then
 taps[#taps+1]=mem:install_read_tap(status,status,'Tiger-Heli bomb before body damage',function(a,d)
  if busy or pc.value~=0x1a4f then return end
  busy=true
  local result
  if pending then
   -- A requested bomb did not reach the native stock write. Deliver the
   -- original body hit at the next update, even if its projectile was removed.
   if mem:read_u8(request)&6==2 then mem:write_u8(request,mem:read_u8(request)&~2) end
   result=d|0x40
   pending=nil
  elseif d&0x40~=0 then
   stats.contacts=stats.contacts+1
   if frame<protected_until then
    result=d&~0x40
    mem:write_u8(status,result)
   elseif mem:read_u8(stock)>0 and mem:read_u8(request)&2==0 then
    pending=true
    stats.attempts=stats.attempts+1
    -- Same two writes as the native B button branch at 1AE3-1AE6.
    mem:write_u8(request,mem:read_u8(request)|2)
    mem:write_u8(0xc347,0)
    result=d&~0x40
   end
  end
  busy=false
  return result
 end)
 taps[#taps+1]=mem:install_write_tap(stock,stock,'Tiger-Heli native bomb consumption',function()
  if not pending or pc.value~=0x235b then return end
  mem:write_u8(status,mem:read_u8(status)&~0x40)
  pending=nil
  protected_until=frame+29
  stats.consumed=stats.consumed+1
 end)
end

local saved={}
local function restore_sprites()
 for index,value in pairs(saved) do sprites:write(index,value) end
 saved={}
end

local function order_projectiles()
 local incoming={}
 for actor=0xc62d,0xc71d,0x10 do
  local slot=mem:read_u8(actor+0x0f)
  if slot>=0xeb and slot<=0xff and mem:read_u8(actor+6)&0xc0==0x80 then
   incoming[slot]=true
  end
 end
 local normal,projectiles={},{}
 for slot=0xeb,0xff do
  local destination=incoming[slot] and projectiles or normal
  destination[#destination+1]=slot
 end
 if #projectiles==0 then return end
 local buffer={}
 for i=0xeb*4,0xff*4+3 do buffer[i]=sprites:read(i) end
 local dest=0xeb
 for _,group in ipairs({normal,projectiles}) do
  for _,slot in ipairs(group) do
   if slot~=dest then
    for lane=0,3 do
     local index=dest*4+lane
     local value=buffer[slot*4+lane]
     if value~=buffer[index] then saved[index]=buffer[index];sprites:write(index,value) end
    end
   end
   dest=dest+1
  end
 end
end

local function sprite_position(slot)
 local at=slot*4
 local x=(sprites:read(at+1)|((sprites:read(at+2)&1)<<8))-13
 local y=sprites:read(at+3)-17
 if flip:read(0)~=0 then x,y=284-x,(206-y)&255 end
 if y>248 then y=y-256 end
 return x,y
end

emu.register_frame_done(function()
 frame=frame+1
 if next(saved) then restore_sprites() end
 _G.stg_tigerh.point=nil
 if opt.dot and mem:read_u8(status)&0xc0==0x80 then
  local box_x=opt.small and 1 or (mem:read_u8(body+0x0b)-mem:read_u8(body+0x0c))
  local box_y=opt.small and 0 or (mem:read_u8(body+0x0d)-mem:read_u8(body+0x0e))
  local a,c=sprite_position(0xf4)
  local b=sprite_position(0xf6)
  local _,d=sprite_position(0xf5)
  local direction=flip:read(0)~=0 and -1 or 1
  local x=(a+b)//2+8+direction*box_x
  local y=(c+d)//2+8+direction*box_y
  if x>=0 and x<screen.width and y>=0 and y<screen.height then
   _G.stg_tigerh.point={x=x,y=y};draw(screen,x,y,0)
  end
 end
 if opt.layer~=false then
  coroutine.wrap(function()
   local delay=screen:time_until_pos(240)-0.0000001
   if delay>0 and emu.wait(delay) then order_projectiles() end
  end)()
 end
end)

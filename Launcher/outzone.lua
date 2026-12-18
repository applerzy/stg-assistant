-- Out Zone (world). Both players have independent bomb counters.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local pc=cpu.state.CURPC or cpu.state.PC
local read=cpu.spaces.program
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local order=dofile(folder..'/toaplan_sprite_order.lua')
local fcu=machine.devices[':fcu'] or machine.devices[':']
local buffer=emu.item(assert(fcu.items['0/m_buffered_spriteram']))
local sizes=emu.item(assert(fcu.items['0/m_buffered_spritesizeram']))
local flip=emu.item(assert(fcu.items['0/m_flipscreen'] or fcu.items['0/m_fcu_flipscreen']))
local players={0x241e3a,0x241eba}
local f,taps,pending=0,{},{}
local stats={small=0,attempts=0,consumed=0,layer=0}
local report={stats=stats,taps=taps}
_G.stg_outzone=report

local function playing() return read:read_u16(0x240bc8)&0x8000==0 end
local function active(a) return read:read_u16(a)&0xf000==0x8000 end
local extents={ [0x16574]=true,[0x16588]=true,[0x165a2]=true,[0x165ae]=true,[0x165f2]=true }
local hits={ [0x165d4]=true,[0x16620]=true,[0x1665e]=true }
for id,a in ipairs(players) do
 if opt.small then
  taps[#taps+1]=read:install_read_tap(a+0x10,a+0x17,'Out Zone received collision bounds',function(_,data,mask)
   if mask==0xffff and extents[pc.value] and playing() then
    stats.small=stats.small+1
    return math.min(data,0x100)
   end
  end)
 end
 if opt.auto then
  taps[#taps+1]=read:install_write_tap(a,a+1,'Out Zone received collision',function(_,data,mask)
   if mask&0xff00==0 or data&0xf000~=0xa000 or not hits[pc.value] or not playing() then return end
   if pending[id] then return data&0xdfff end
   if read:read_u16(a+0x1c)==0 or read:read_u16(a+2)&0x8000~=0 or read:read_u16(a+0x26)~=0
     or read:read_u8(a+3)&2~=0 or read:read_u8(0x240b47)&0x40~=0
     or read:read_u16(0x240bf8)&0x3000~=0 then return end
   pending[id]=f
   stats.attempts=stats.attempts+1
   return data&0xdfff
  end)
  local input=0x240c24+id*2
  taps[#taps+1]=read:install_read_tap(input,input+1,'Out Zone native B request',function(_,data,mask)
   if pc.value==0x35fa and mask==0xffff and pending[id] then return data|0x20 end
  end)
  taps[#taps+1]=read:install_write_tap(a+0x1c,a+0x1d,'Out Zone native bomb debit',function()
   if pc.value==0x4b6e and pending[id] then
    pending[id]=nil
    stats.consumed=stats.consumed+1
   end
  end)
 end
end

local function live(slot)
 return buffer:read(slot)&0x8000==0 and buffer:read(slot+1)~=0
end
local function sample(a)
 local slot=read:read_u16(a+0x1e)
 if (slot~=0x250 and slot~=0x258) or not active(a) then return end
 local palette=read:read_u16(a+6)&0x3f
 if buffer:read(slot+1)&0x3f~=palette then slot=slot~8 end
 if not live(slot) or buffer:read(slot+1)&0x3f~=palette then return end
 local s=sizes:read((buffer:read(slot+1)>>6)&63)
 local x,y=buffer:read(slot+2)>>7,buffer:read(slot+3)>>7
 if x>=384 then x=x-512 end
 if y>=384 then y=y-512 end
 x=x+(s&15)*4;y=y+((s>>4)&15)*4
 local flipped=flip:read(0)
 if flipped==true or flipped==1 then x=screen.width-x;y=screen.height-y end
 if x>=0 and x<screen.width and y>=0 and y<screen.height then return {x=x,y=y} end
end
local function projectiles()
 local enemy={}
 -- Dedicated enemy projectile slots. Ownership does not depend on animation.
 for slot=0x1d0,0x24c,4 do
  local tile=buffer:read(slot)
  local impact=tile>=0x20c0 and tile<=0x20c2 and buffer:read(slot+1)==0xb075
  if live(slot) and not impact then enemy[slot]=true end
 end
 -- Only the damaging head of the homing shot, before its impact animation.
 for slot=0x360,0x3b0,0x10 do
  local attr=buffer:read(slot+1)
  if live(slot) and (attr==0x936e or attr==0x9378) then enemy[slot]=true end
 end
 if order(buffer,live,enemy) then stats.layer=stats.layer+1 end
end

local points={}
emu.register_frame_done(function()
 f=f+1
 for id,requested in pairs(pending) do
  if f-requested>=2 then
   pending[id]=nil
   local a=players[id]
   if playing() and active(a) then read:write_u16(a,read:read_u16(a)|0x2000) end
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
    for id,a in ipairs(players) do points[id]=sample(a) end
   end
   if opt.layer~=false then projectiles() end
  end)()
 end
end)


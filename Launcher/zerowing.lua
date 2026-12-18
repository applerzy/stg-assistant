-- Zero Wing, two-player simultaneous arcade set.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem=cpu.spaces.program
local pc=cpu.state.CURPC or cpu.state.PC
local screen=machine.screens[':screen']
local fcu=machine.devices[':fcu'] or machine.devices[':']
local buffer=emu.item(fcu.items['0/m_buffered_spriteram'])
local flip=emu.item(fcu.items['0/m_flipscreen'] or fcu.items['0/m_fcu_flipscreen'])
local draw=dofile(folder..'/hitpoint_style.lua')
local order=dofile(folder..'/toaplan_sprite_order.lua')
local planes={0x80000,0x80030}
local geometry={[0xc3c8]=true,[0xc3cc]=true,[0xc3d6]=true,[0xc3da]=true}
local projectile_slots={0x54,0x58,0x3f8}
for slot=0x398,0x3f0,4 do projectile_slots[#projectile_slots+1]=slot end
local taps={}
local stats={small=0,layer=0}
local report={taps=taps,stats=stats}
_G.stg_zerowing=report

-- The palette write at this instruction toggles full-screen red when an
-- enemy is destroyed. Keep the existing palette word on that write alone.
taps[#taps+1]=mem:install_write_tap(0x480016,0x480017,'Zero Wing enemy destruction palette',function(_,v,mask)
 if pc.value==0x186 and mask==0xffff then return v~0x8000 end
end)

local function playing() return mem:read_u8(0x81b6b)&0x80==0 and mem:read_u8(0x81b6b)&4~=0 end
if opt.small then
 for _,plane in ipairs(planes) do
  taps[#taps+1]=mem:install_read_tap(plane+0x18,plane+0x1f,'Zero Wing received hitbox',function(_,v,mask)
   if mask==0xffff and geometry[pc.value] and cpu.state.A0.value==plane and playing() then
    local enemy=cpu.state.A1.value
    if enemy==0x80990 or enemy==0x80cf0 then
     stats.small=stats.small+1
     return math.min(v,0x100)
    end
   end
  end)
 end
end

local function live(slot) return buffer:read(slot)&0x8000==0 and buffer:read(slot+1)~=0 end
local function sample(plane)
 if mem:read_u16(plane)&0xf000~=0x8000 then return end
 local slot=mem:read_u16(plane+0xe)
 if slot==0 or slot+3>=buffer.count or not live(slot) then return end
 local x=((buffer:read(slot+2)+mem:read_u16(plane+0x20))>>7)&511
 local y=((buffer:read(slot+3)+mem:read_u16(plane+0x22))>>7)&511
 if x>=384 then x=x-512 end
 if y>=384 then y=y-512 end
 local flipped=flip:read(0)
 if flipped==true or flipped==1 then x=320-x;y=272-y end
 if x>=0 and x<320 and y>=16 and y<256 then return {x=x,y=y-16} end
end

local points={}
emu.register_frame_done(function()
 report.points=points
 for id,point in pairs(points) do draw(screen,point.x,point.y,id-1) end
 points={}
 if playing() and (opt.dot or opt.layer~=false) then
  coroutine.wrap(function()
   local delay=screen:time_until_pos(256)-0.0000001
   if delay<=0 or not emu.wait(delay) then return end
   if opt.dot then
    for id,plane in ipairs(planes) do points[id]=sample(plane) end
   end
   if opt.layer~=false then
    local enemy={}
    for _,slot in ipairs(projectile_slots) do
     if live(slot) and buffer:read(slot)~=0x2f6 then enemy[slot]=true end
    end
    if order(buffer,live,enemy) then stats.layer=stats.layer+1 end
   end
  end)()
 end
end)

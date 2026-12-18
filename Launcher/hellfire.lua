-- Hellfire (2P arcade set). Button B changes shot direction.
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
local flip=emu.item(assert(fcu.items['0/m_flipscreen'] or fcu.items['0/m_fcu_flipscreen']))
local planes={0x41d30,0x41d90}
local taps={}
local stats={small=0,layer=0}
local report={taps=taps,stats=stats}
_G.stg_hellfire=report

local geometry={
 [0x24b8]=true,[0x2836]=true, -- native against enemy projectiles
 [0x2bb2]=true,[0x2bc2]=true,[0x2be2]=true,[0x2bf2]=true,[0x2c1a]=true, -- enemy hulls
}
if opt.small then
 for _,plane in ipairs(planes) do
  taps[#taps+1]=mem:install_read_tap(plane+0x18,plane+0x1f,'Hellfire incoming hitbox',function(_,value,mask)
   if mask==0xffff and geometry[pc.value] then
    stats.small=stats.small+1
    return math.min(value,0x100)
   end
  end)
 end
end

local function live(slot) return buffer:read(slot)&0x8000==0 and buffer:read(slot+1)~=0 end
local function sample(plane)
 if mem:read_u16(plane)&0xf000~=0x8000 then return end
 local slot=mem:read_u16(plane+0xe)
 if slot==0 or slot+3>=buffer.count or not live(slot) then return end
 local x=((buffer:read(slot+2)+mem:read_u16(plane+0x20))>>7)&0x1ff
 local y=((buffer:read(slot+3)+mem:read_u16(plane+0x22))>>7)&0x1ff
 if x>=384 then x=x-512 end
 if y>=384 then y=y-512 end
 local flipped=flip:read(0)
 if flipped==true or flipped==1 then x=320-x;y=272-y end
 if x>=0 and x<320 and y>=16 and y<256 then return {x=x,y=y-16} end
end
local function projectiles()
 local enemy={}
 -- Native enemy projectile slots and the palette of their impact burst.
 for slot=0x398,0x3f4,4 do
  if live(slot) and buffer:read(slot+1)~=0x8049 then enemy[slot]=true end
 end
 if order(buffer,live,enemy) then stats.layer=stats.layer+1 end
end

local points={}
emu.register_frame_done(function()
 report.points=points
 for id,point in pairs(points) do draw(screen,point.x,point.y,id-1) end
 points={}
 if opt.dot or opt.layer~=false then
  coroutine.wrap(function()
   -- Hellfire's visible beam area is 16..255, unlike the vertical games.
   local delay=screen:time_until_pos(256)-0.0000001
   if delay<=0 or not emu.wait(delay) then return end
   if opt.dot then
    for id,plane in ipairs(planes) do points[id]=sample(plane) end
   end
   if opt.layer~=false then projectiles() end
  end)()
 end
end)


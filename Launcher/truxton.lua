-- Truxton (export) uses one on-screen ship and swaps native player state between turns.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local config=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(config:read('*a'));config:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem=cpu.spaces.program
local pc=cpu.state.CURPC or cpu.state.PC
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local order=dofile(folder..'/toaplan_sprite_order.lua')
local fcu=machine.devices[':fcu'] or machine.devices[':']
local buffer=emu.item(assert(fcu.items['0/m_buffered_spriteram']))
local sizes=emu.item(assert(fcu.items['0/m_buffered_spritesizeram']))
local flip=emu.item(assert(fcu.items['0/m_flipscreen'] or fcu.items['0/m_fcu_flipscreen']))
local plane,bomb=0x81820,0x80ae0
local first,last=0x81520,0x81800
local frame,pending,taps,stats=0,nil,{}, {small=0,attempts=0,consumed=0,layer=0}
local report={taps=taps,stats=stats}
_G.stg_truxton=report

-- Bit 7 identifies the attract/demo cycle, which uses the same ship record.
local function playing() return mem:read_u8(0x81cfd)&0x80==0 end
local function player() return ((mem:read_u8(0x81d01)>>6)&1)+1 end
local function is_shot(a) return a>=first+0x18 and a<=last+0x18 and (a-first-0x18)%0x20==0 end
local hit_pc={[0x1a66]=true,[0x1a9e]=true,[0x1ae2]=true}
if opt.small then
 local ram={[0x1afe]=true,[0x1b0c]=true,[0x1b22]=true,[0x1b2e]=true}
 local shot={[0x1b40]=true,[0x1b48]=true,[0x1b58]=true,[0x1b5e]=true}
 taps[#taps+1]=mem:install_read_tap(plane+8,plane+15,'Truxton received collision geometry',function(_,data,mask)
  local p=pc.value
  if mask==0xffff and (ram[p] or shot[p] and is_shot(cpu.state.A6.value)) and playing() then
   stats.small=stats.small+1
   return math.min(data,0x100)
  end
 end)
end
if opt.auto then
 taps[#taps+1]=mem:install_write_tap(plane+0x18,plane+0x19,'Truxton received collision',function(_,data,mask)
  if mask&0xff00==0 or data&0xe000~=0xc000 or not hit_pc[pc.value] or not playing() then return end
  if pending then return data&0xbfff end
  if mem:read_u16(plane+0x26)==0 or mem:read_u16(bomb+0x18)~=0 then return end
  pending=frame
  mem:write_u8(plane+0x1b,mem:read_u8(plane+0x1b)|8)
  stats.attempts=stats.attempts+1
  return data&0xbfff
 end)
 taps[#taps+1]=mem:install_write_tap(plane+0x26,plane+0x27,'Truxton native bomb debit',function()
  if pc.value==0x65e0 and pending then
   pending=nil
   stats.consumed=stats.consumed+1
  end
 end)
end

local function live(slot)
 return buffer:read(slot)&0x8000==0
end
local function sample()
 local slot=mem:read_u16(plane+0x1e)
 if slot==0 or slot%4~=0 or slot+3>=buffer.count or not live(slot)
     or mem:read_u16(plane+0x18)&0x6000~=0 then return end
 local attr=buffer:read(slot+1)
 local size=sizes:read((attr>>6)&63)
 if (size&15)<2 or ((size>>4)&15)<2 then return end
 local x,y=buffer:read(slot+2)>>7,buffer:read(slot+3)>>7
 if x>=384 then x=x-512 end
 if y>=384 then y=y-512 end
 x=x+(size&15)*4;y=y+((size>>4)&15)*4
 local flipped=flip:read(0)
 if flipped==true or flipped==1 then x=screen.width-x;y=screen.height-y end
 if x>=0 and x<screen.width and y>=0 and y<screen.height then return {x=x,y=y} end
end
local function projectile_order()
 local enemy={}
 -- These FCU slots belong to the 24 enemy projectiles. The latched frame
 -- can still show the preceding animation tile after the CPU advances it.
 for slot=0x334,0x390,4 do
  -- The native clear routine leaves tile and attributes both zero.
  if live(slot) and buffer:read(slot+1)~=0 then enemy[slot]=true end
 end
 if order(buffer,live,enemy) then stats.layer=stats.layer+1 end
end

local points={}
emu.register_frame_done(function()
 frame=frame+1
 if pending and frame-pending>=2 then
  pending=nil
  mem:write_u8(plane+0x1b,mem:read_u8(plane+0x1b)&0xf7)
  if playing() and mem:read_u16(plane+0x18)&0xe000==0x8000 then
   mem:write_u16(plane+0x18,mem:read_u16(plane+0x18)|0x4000)
  end
 end
 report.points=points
 for id,point in pairs(points) do draw(screen,point.x,point.y,id-1) end
 points={}
 if playing() and (opt.dot or opt.layer~=false) then
  coroutine.wrap(function()
   local delay=screen:time_until_pos(240)-0.0000001
   if delay<=0 or not emu.wait(delay) then return end
   if opt.dot then points[player()]=sample() end
   if opt.layer~=false then projectile_order() end
  end)()
 end
end)


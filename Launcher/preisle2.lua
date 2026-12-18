local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(file:read('*a'))
file:close()
local m=manager.machine
local cpu=m.devices[':maincpu']
local mem=cpu.spaces.program
local scr=m.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local taps,points={},{}
local pc=cpu.state.CURPC or cpu.state.PC
local players={[0x105000]=1,[0x106280]=2}
local pending={}
_G.stg_preisle2={points=points,taps=taps}
if opt.small then
 -- Only the player damage comparisons use the reduced rectangle.
 taps[#taps+1]=mem:install_read_tap(0x10840c,0x108413,'Prehistoric Isle 2 player rectangle',function(a,v,mask)
  if pc.value<0x4184 or pc.value>0x42a4 or not players[cpu.state.A4.value] or mask~=0xffff then return end
  -- Negative contact codes dispatch pickups and scripted events.
  if mem:read_i16(cpu.state.A2.value+0x50)<0 then return end
  if a<0x108410 then return (v+3)&0xffff end
  return 2
 end)
end
if opt.auto then
 for p in pairs(players) do
  taps[#taps+1]=mem:install_read_tap(p+0x7c,p+0x7d,'Prehistoric Isle 2 pending damage',function(_,v)
   if pc.value~=0x10f24 or v&255~=0 or mem:read_i16(p+0x2e)<0 or mem:read_u8(p+0x71)==0
      or mem:read_u8(p+0x54)&10~=0 or mem:read_u8(p+0x5d)~=4 or mem:read_u8(0x10d756)&4~=0 then return end
   pending[p]=mem:read_u16(p+0x2e)
   return v|1
  end)
  taps[#taps+1]=mem:install_read_tap(p+0x5c,p+0x5d,'Prehistoric Isle 2 native bomb button',function(_,v)
   if pc.value==0x1279a and pending[p] then
    pending[p]=nil
    return v|0x8000
   end
  end)
 end
end
-- The native sprite list already draws hostile projectiles over both ships.
-- SCB3 Y counts upward from 512, with 16 cropped lines.
local marks={}
for p,id in pairs(players) do
 taps[#taps+1]=mem:install_read_tap(p+0x34,p+0x35,'Prehistoric Isle 2 sprite projection',function()
  if pc.value==0x3804 and cpu.state.A2.value==p and mem:read_u8(p+0xf)&0x80~=0 then
   marks[id]={x=mem:read_i16(p+0x20),y=496-mem:read_i16(p+0x22)}
  end
 end)
end
emu.register_frame_done(function()
 for p,id in pairs(players) do
  points[id]=marks[id]
  if opt.dot and marks[id] then draw(scr,marks[id].x,marks[id].y,id-1) end
  if pending[p] then mem:write_u16(p+0x2e,pending[p]);pending[p]=nil end
 end
 marks={}
end)

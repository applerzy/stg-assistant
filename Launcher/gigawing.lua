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
_G.stg_gigawing={points=points,taps=taps}
local bounds={[0x23968]=1,[0x2396e]=2,[0x23976]=1,[0x2397c]=2}
local players={0xffadea,0xffaeaa}
for id,p in ipairs(players) do
 if opt.small then
  -- The hostile shot test uses half-open intervals on both axes.
  taps[#taps+1]=mem:install_read_tap(p+0x16,p+0x1d,'Giga Wing shot bounds',function()
   return bounds[pc.value]
  end)
 end
 if opt.auto then
  local input=0xff73be+(id-1)*2
  taps[#taps+1]=mem:install_read_tap(input,input+1,'Giga Wing native bomb',function(_,v)
   if pc.value==0x42a72 and cpu.state.A6.value==p and mem:read_u16(p)&0xf0cc==0x9004
      and mem:read_u16(0xff72e0+(id-1)*2)>0 then return v|8 end
  end)
 end
end
-- CPS2 already draws enemy shots above the ships.
-- Four frames separate world coordinates from the visible CPS2 objects.
local history={{},{},{},{}}
local slot=1
emu.register_frame_done(function()
 local frame=history[slot]
 for id,p in ipairs(players) do
  local mark=frame[id]
  points[id]=mark
  if opt.dot and mark then draw(scr,mark.x,mark.y,id-1) end
  frame[id]=nil
  if mem:read_u16(p)&0xa004==0x8004 and mem:read_u16(0xff727c)&0x0803==0 then
   local x,y=mem:read_i16(p+10),224-mem:read_i16(p+14)
   if x>=0 and x<384 and y>=0 and y<224 then frame[id]={x=x,y=y} end
  end
 end
 slot=slot%4+1
end)

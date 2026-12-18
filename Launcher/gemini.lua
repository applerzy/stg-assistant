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
local pc=cpu.state.PC
_G.stg_gemini={points=points,taps=taps}
if opt.small then
 -- C holds the attack's centre offset. B combines its radius with the ship's.
 taps[#taps+1]=mem:install_read_tap(0xc970,0xca3f,'Gemini Wing player overlap',function(address)
  if pc.value~=0x9906 or address%8~=4 then return end
  local bc=cpu.state.BC.value
  cpu.state.BC.value=bc-0x600
 end)
 taps[#taps+1]=mem:install_read_tap(0xc96c,0xc96d,'Gemini Wing rival overlap',function()
  if pc.value==0x984d then cpu.state.BC.value=(cpu.state.BC.value&0xff00)|6 end
 end)
 taps[#taps+1]=mem:install_read_tap(0xc92c,0xc92d,'Gemini Wing second rival overlap',function()
  if pc.value==0x9897 then cpu.state.BC.value=(cpu.state.BC.value&0xff00)|6 end
 end)
end
-- The native DMA copies the enemy pool before the two ships. Move only
-- overlapping 8-pixel shots, keeping every other sprite in native order.
local function overlaps(a,p)
 return mem:read_u8(p)==0x3c and mem:read_u8(p+2)&7==2
    and math.abs(mem:read_u8(a+4)-mem:read_u8(p+4)-12)<20
    and math.abs(mem:read_u8(a+5)-mem:read_u8(p+5)-12)<20
end
if opt.layer~=false then
 taps[#taps+1]=mem:install_write_tap(0xedff,0xedff,'Gemini Wing enemy shot priority',function()
  local front={}
  local dst
  for a=0xec70,0xedf8,8 do
   if a<0xed40 and mem:read_u8(a)==0x44 and mem:read_u8(a+2)==0 and mem:read_u8(a+3)==0x40
      and (overlaps(a,0xedf8) or overlaps(a,0xedf0)) then
    dst=dst or a
    front[#front+1]={mem:read_u32(a),mem:read_u32(a+4)}
   elseif dst then
    mem:write_u32(dst,mem:read_u32(a))
    mem:write_u32(dst+4,mem:read_u32(a+4))
    dst=dst+8
   end
  end
  for _,sprite in ipairs(front) do
   mem:write_u32(dst,sprite[1])
   mem:write_u32(dst+4,sprite[2])
   dst=dst+8
  end
 end)
end
emu.register_frame_done(function()
 for i,base in ipairs({0xcaf8,0xcaf0}) do
  points[i]=nil
  if mem:read_u8(base)==0x3c and mem:read_u8(base+2)&7==2 then
   local x=mem:read_u8(base+5)+16
   local y=mem:read_u8(base+4)
   if x<256 and y<224 then
    points[i]={x=x,y=y}
    if opt.dot then draw(scr,x,y,i-1) end
   end
  end
 end
end)

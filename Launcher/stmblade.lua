local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(file:read('*a'))
file:close()
local m=manager.machine
local mem=m.devices[':maincpu'].spaces.program
local scr=m.screens[':screen']
local draw=dofile(dir..'/hitpoint_style.lua')
local players={0x16c,0x1ac}
local points={}
_G.stg_stmblade={points=points}

local function B(s) return (s:gsub('%s+',''):gsub('%x%x',function(x) return string.char(tonumber(x,16)) end)) end
local function put(a,s) for i=1,#s do mem:write_direct_u8(a+i-1,s:byte(i)) end end
local function copy(a,n) local t={} for i=0,n-1 do t[i+1]=string.char(mem:read_u8(a+i)) end return table.concat(t) end
local function jmp(a) return B('d6f3')..string.pack('<I4',a) end

-- Zero-padded V60 ROM code cave at 0xFFFC00..0xFFFEFF
if opt.small then
 -- Shift small hitbox forward to match true fuselage/cockpit center (+4px jets 0..2, +9px prop plane 3).
 -- Enemy/boss collision (0xF3985E..0xF39873): closed 3x3 around (2[R10]+fwd, 6[R10]).
 local cb=0xfffe20
 put(cb, B(
  'b880e34a08000000 750600 8220e5 8220e4'
  ..'1b4062 1b4163 8220f4ffff 8221f4ffff 8222e1 8223e1')..jmp(0xf39874))
 put(0xf3985e, jmp(cb)..B('cdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd'))
 -- Widen outer pre-filter top bound (0xF399FB: R2 = 2[R10]+13) so craft 3's +9..+10 core is never skipped.
 put(0xf399fd, B('ed'))
 -- Enemy shot collision (0xF39AC2, after item pickups 0x54/58/5c/60 already branched):
 -- preserve wide R0..R3 for remaining loop items, re-test bullet box against shifted 3x3 core.
 local c=0xfffe60
 put(c, B(
  'ecef'
  ..'1b204a02000000 1b214a06000000'
  ..'b880e34a08000000 750600 8220e5 8220e4'
  ..'1b4062 1b4163 8220f4ffff 8221f4ffff 8222e1 8223e1'
  ..'1b244d02000000 82240800 ba4264 7f4400'
  ..'1b244d02000000 82240804 ba4064 7c3300'
  ..'1b254d06000000 82250802 ba4365 7f2200'
  ..'1b254d06000000 82250806 ba4165 7c1100'
  ..'e4ef f04a10000000')..jmp(0xf39ac8)..B('e4ef')..jmp(0xf39a70))
 put(0xf39ac2, jmp(c))
end

if opt.auto then
 -- Unified death entry 0xF39ADC: if bomb stock > 0 and no active bomb for this player,
 -- invoke exact native bomb launch (0xF0F0D6..0xF0F11A), clear enemy shots, grant 30f invincibility.
 local c=0xfffc80
 put(c, B(
  'f04a1c000000 747f00'
  ..'f04b00000000 757600'
  ..'ecf4ffffff1f 2d4b6e 2d4b6f 842ff410000000 2d4a6b')
  ..copy(0xf0f0d6,0x45)
  ..B('0980e24b0f000000 0980f41e4b10000000 e4f4ffffff1f ca'
  ..'f0e3 740f00 f2f39c290000')..jmp(0xf39ae7)..jmp(0xf39b00))
 put(0xf39adc, jmp(c)..B('cdcdcdcdcd'))
end

if opt.layer~=false then
 -- Native 0xF1188D draws 0x244C (items + enemy shots) before player ships (0xF118B3).
 -- Split into two passes via scratch byte 0x29FE: items/sparks before players, real enemy shots after players.
 local disp,pend,trig=0xfffd1c,0xfffd89,0xfffdb5
 put(disp, B(
  '0d214008000000 f0f3fe290000 752c00'
  ..'b821f454 744d00 b821f458 744600 b821f45c 743f00 b821f460 743800 b821f480 733100')
  ..jmp(0xf118a8)
  ..B('f561 742c00 b821f480 732500'
  ..'b821f454 741e00 b821f458 741700 b821f45c 741000 b821f460 740900'
  ..'d6c16baaf100')..jmp(0xf118a8))
 put(pend, B('f0f3fe290000 741800 0980e0f3fe290000 0d20f3d0000000')
  ..jmp(0xf11932)..B('b880e1f39b000000')..jmp(0xf118bb))
 put(trig, B('0980e1f3fe290000')..jmp(0xf1188d))
 mem:write_u8(0x29fe,0)
 put(0xf1189b, jmp(disp)..B('cdcdcdcdcdcdcd'))
 put(0xf118b3, jmp(pend)..B('cdcd'))
 put(0xf1192b, jmp(trig)..B('cd'))
end

if opt.dot then
 -- Capture rendered ship (R5, R6) directly from F15A2C into scratch RAM 0x29F0..0x29F7.
 local c=0xfffdc3
 put(c, B(
  'bc20f46c010000 751e00'
  ..'1b05f3f0290000 1b06f3f2290000 bc20f46c010000')..jmp(0xf15a49)
  ..B('1b05f3f4290000 1b06f3f6290000 bc20f46c010000')..jmp(0xf15a49))
 put(0xf15a42, jmp(c)..B('cd'))
 mem:write_i16(0x29f0,-999); mem:write_i16(0x29f4,-999)
 emu.register_frame_done(function()
  local active=mem:read_u8(0x9b)
  local flip=(mem:read_u16(0x1c0074)&0x1000)~=0
  for id,p in ipairs(players) do
   points[id]=nil
   local base=0x29f0+(id-1)*4
   local rawx,rawy=mem:read_i16(base),mem:read_i16(base+2)
   mem:write_i16(base,-999)
   local st=mem:read_u8(p+0xf)
   if rawx~=-999 and (active&id)~=0 and mem:read_u8(p+0xa)>0 and (st==1 or st==2) then
    local fwd=(mem:read_u8(p+8)==3) and 9 or 4
    local rx=rawx-6+fwd
    local ry=240-rawy
    if flip then rx,ry=351-rx,239-ry end
    if rx>=0 and rx<352 and ry>=0 and ry<240 then
     points[id]={x=rx,y=ry}
     draw(scr,rx,ry,id-1)
    end
   end
  end
 end)
end

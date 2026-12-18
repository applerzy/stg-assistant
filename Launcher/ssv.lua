local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(file:read('*a'))
file:close()
local m=manager.machine
local mem=m.devices[':maincpu'].spaces.program
local scr=m.screens[':screen']
local draw=dofile(dir..'/hitpoint_style.lua')
local two=emu.romname()=='vasara2'
local players=two and {0xe44,0xec7} or {0xc3e,0xcb6}
local function word(a) return mem:read_u16(a) end
local function bytes(s) return (s:gsub(' ',''):gsub('%x%x',function(x) return string.char(tonumber(x,16)) end)) end
local function put(a,s)
 for i=1,#s do mem:write_direct_u8(a+i-1,s:byte(i)) end
end
local function copy(a,n)
 local s=''
 for i=0,n-1 do s=s..string.char(mem:read_u8(a+i)) end
 return s
end
local function jsr(a) return bytes('e8f3')..string.pack('<I4',a) end
-- 128-byte zero padding after the SSV object routine, before the offset table.
local cave=two and 0xf07edc or 0xf065d3
if opt.small then
 local a=two and 0xf119dc or 0xf0e7b0
 -- Redirect just the enemy projectile bounds load. Leave grazing and pickups native.
 -- Character 1 has an asymmetric opaque body. Shift R10 before copying to R12.
 local adjust=bytes('b880e10906 750600')..bytes(two and 'aa2ae1' or '822ae1')
 put(cave,bytes('2d2ef4')..string.pack('<I4',cave+46)..copy(a+4,8)..adjust..copy(a+12,18)..bytes('ca'))
 put(cave+46,string.pack('<hhhh',23,15,26,18))
 put(a,jsr(cave)..bytes('7a1800'))
end
if opt.auto then
 local entry=two and 0xf09bd1 or 0xf0840d
 local bomb=two and 0xf0af40 or 0xf09be3
 local gate=two and 0xf0a5f4 or 0xf09232
 -- Save stock across the native call. Rejected attacks fall through to damage.
 local code=bytes('092a090d ef6a')..jsr(bomb)..bytes('e76a b82a090d 740c00 1b80e00912 1b2ae0 ca')
 local function guard(test,branch)
  code=test..string.char(branch,#code+3,0)..code
 end
 guard(bytes('f0090d'),0x74)
 guard(copy(gate,6),0x75)
 guard(bytes('f20912'),0x74)
 put(cave+56,code..jsr(entry)..bytes('ca'))
 put(two and 0xf09a04 or 0xf0829e,jsr(cave+56))
end
-- Native SSV global list already draws enemy projectiles after both ships.
-- Use the preceding object key: RAM animation advances before the display list.
local previous={}
local function sprite(p)
 local obj=word(p+14)
 if obj==0 then return end
 local key=previous[p]
 previous[p]=word(obj+(two and 10 or 16))
 if not key or key==0 then return end
 for a=0x100000,0x101ff8,8 do
  local k=word(a+2)
  if k>=0x8000 then break end
  if k==key then return a end
 end
end
if opt.dot then
 emu.register_frame_done(function()
  for id,p in ipairs(players) do
   local a=sprite(p)
   if a and mem:read_u8(p)==1 then
    local x,y=word(a+4),word(a+6)+(two and 16 or 0)
    x,y=((x+536)%1024)-512,((y+528)%1024)-512
    if opt.small and mem:read_u8(p+6)==1 then x=x+(two and -1 or 1) end
    if word(0x1c0074)&0x1000~=0 then x,y=359-x,240-y end
    if x>=0 and x<336 and y>=0 and y<240 then draw(scr,x,y,id-1) end
   end
  end
 end)
end


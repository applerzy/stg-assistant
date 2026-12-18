local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local draw=dofile(dir..'/hitpoint_style.lua')
local file=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local a=manager.machine
local c=a.devices[':maincpu']
local m,r=c.spaces.program,c.state
local scr=a.screens[':screen']
local taps={}
_G.stg_rsgun={taps=taps,opt=opt}
local function player(p)
 for i=1,2 do if p~=0 and m:read_u32(0x60740ec+i*4)==p then return i end end
end
-- The damage pass loads signed half extents separately from the graze pass.
if opt.small then
 taps[1]=m:install_read_tap(0x602be4c,0x602c34b,'Silvergun core',function(o,d)
  local pc=r.CURPC.value
  if pc==0x60442aa and player(m:read_u32(o+12)) then return (d+1)&0xffff end
  if pc==0x60442b6 and player(m:read_u32(o+8)) then return d+0x20000 end
  if pc==0x60442c2 and player(m:read_u32(o+8)) then return 1 end
  if pc==0x60442cc and player(m:read_u32(o+4)) then return 0x10000 end
 end)
end

-- Native input decoder runs before the weapon dispatch. Defer a lethal
-- result for that dispatch only. Re-submit it if Hyper did not start.
if opt.auto then
 local pending={}
 local function hyper(o,d)
  local pc=r.CURPC.value
  if pc==0x6047e04 or pc==0x6047ed2 then
   if pending[o-0xa0]=='press' then return d|0x7000000 end
  elseif pc==0x6047d2a or pc==0x6047d62 then
   local p=o-0x54
   if not player(p) then return end
   if pc==0x6047d2a then
    if pending[p] then
     pending[p]=nil
     if m:read_u32(p+16)&0x40000==0 then pending[p]='reject' end
    elseif d&512~=0 and m:read_u32(p+80)>=20000 and m:read_u16(p+144)==0 and m:read_u32(p+16)&0x40000==0 then
     pending[p]='press'
    end
   end
   if pending[p]=='reject' then
    if pc==0x6047d62 then pending[p]=nil end
    return d|512
   elseif pending[p] then return d&~512 end
  end
 end
 local bound={}
 emu.register_frame_done(function()
  for i=1,2 do
   local p=m:read_u32(0x60740ec+4*i)
   if p<0x6000000 or p>=0x6100000 then p=nil end
   if bound[i]~=p then
    if bound[i] then
     pending[bound[i]]=nil
     taps[i*2]:remove()
     taps[i*2+1]:remove()
    end
    bound[i]=p
    if p then
     taps[i*2]=m:install_read_tap(p+84,p+87,'Silvergun damage '..i,hyper)
     taps[i*2+1]=m:install_read_tap(p+160,p+163,'Silvergun input '..i,hyper)
    end
   end
  end
 end)
end

-- VDP1 local origin (176,112). Native bullet commands follow the ships.
local displayed={}
emu.register_frame_done(function()
 if not opt.dot then return end
 -- The framebuffer being presented uses the previous VDP1 command list.
 for id,pos in pairs(displayed) do draw(scr,pos[1],pos[2],id-1) end
 displayed={}
 for b=0x5c000c0,0x5c07fe0,32 do
  local ctl=m:read_u16(b)
  if ctl&0x8000~=0 then break end
  local pal=m:read_u16(b+6)
  if (pal==0x400 or pal==0x410) and ctl&0xffef==0xa01 and m:read_u16(b+10)==0x418 then
   local id=pal==0x400 and 1 or 2
   local x,y=m:read_i16(b+12)+177,m:read_i16(b+14)+114
   local p=m:read_u32(0x60740ec+id*4)
   if p>=0x6000000 and p<0x6100000 and x>=0 and x<352 and y>=0 and y<224 then displayed[id]={x,y} end
  end
 end
end)

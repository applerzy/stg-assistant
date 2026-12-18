-- Hyper Duel (Japanese arcade set 1), Imagetek I4220 and sub-68000.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(f:read('*a'));f:close()
local m=manager.machine
local sub=m.devices[':sub'];local mem=sub.spaces.program
local pc=sub.state.CURPC or sub.state.PC
local v=m.devices[':vdp'];local scr=m.screens[':screen']
local sprite=emu.item(m.devices[':vdp:spriteram'].items['0/m_buffered'])
local function item(n) return emu.item((assert(v.items['0/m_'..n],n))) end
local sx,sy=item('sprite_xoffset'),item('sprite_yoffset')
local rx,ry=item('screen_xoffset'),item('screen_yoffset')
local flip=item('screen_flip')
local draw=dofile(folder..'/hitpoint_style.lua')
local p={0xffab00,0xffac80}
local st={p=p,points={},taps={},checks={0,0},sample={},options=opt}
_G.stg_hyprduel=st
local old={};local reading=false
local pcs={[0xfecdfa]=0xa,[0xfecdfe]=0xe,[0xfece02]=8,[0xfece0c]=0xc,[0xfeceae]=0xa,[0xfeceb2]=0xe,[0xfeceb6]=8,[0xfecec0]=0xc}
local function s(d) return d>=0x8000 and d-0x10000 or d end
local function offset(b,lo,hi)
 return math.floor(s(mem:read_u16(b+lo))+mem:read_u16(b+hi)*0.5+0.5)
end
if opt.small then
 for i,b in ipairs(p) do
  st.taps[i]=mem:install_read_tap(b+8,b+15,'Native Hyper Duel damage core P'..i,function(a,d)
   if reading or not opt.small then return end
   local o=pcs[pc.value]
   if not o or a~=b+o or (sub.state.A0.value&0xffffff)~=b then return end
   st.checks[i]=st.checks[i]+1
   if o==0xa or o==0xe then return 3 end
   reading=true
   local v=(offset(b,o,o+2)-1)&0xffff
   reading=false
   return v
  end)
 end
end
emu.register_frame_done(function()
 for i,b in ipairs(p) do
  st.points[i]=nil
  local prev=old[i]
  local slot=46+4*(i-1)
  local x,y=sprite:read(slot*4),sprite:read(slot*4+1)
  if prev and x>>11~=31 and y>>10==29 and (x&0x7ff)>0 and (y&0x3ff)>0 then
   x=(x&0x7ff)-(sx:read(0)-rx:read(0)-1)+prev[1]
   y=(y&0x3ff)-(sy:read(0)-ry:read(0)-1)+prev[2]
   if flip:read(0)~=0 then x=2*(rx:read(0)+1)-x;y=2*(ry:read(0)+1)-y end
   if x>=0 and x<scr.width and y>=0 and y<scr.height then
    st.points[i]={x,y}
    if opt.dot then draw(scr,x,y,i-1) end
   end
  end
  local mode=mem:read_u16(b+0x12)
  local a,c,w,h=s(mem:read_u16(b+8)),s(mem:read_u16(b+12)),mem:read_u16(b+10),mem:read_u16(b+14)
  if mem:read_u16(b)~=0 and mode<=4 and w>0 and h>0 then
   old[i]={a+w*0.5,c+h*0.5}
   if opt.small then old[i][1]=math.floor(old[i][1]+0.5);old[i][2]=math.floor(old[i][2]+0.5) end
  else old[i]=nil end
 end
end,'frame')

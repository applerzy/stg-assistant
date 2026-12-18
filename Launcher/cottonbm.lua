-- Cotton Boomerang (ST-V). Incoming body contacts are refined before native response.
if _G.stg_cottonbm then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local m,r=cpu.spaces.program,cpu.state
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local players={0x60d5238,0x60d60d8}
local taps,points,core,pending,guard,failed,cache={},{},{},{},{},{},{}
local stocks={0x60d3f85,0x60d50b1}
local mirrors={0x60d6021,0x60d6ec1}
local suppress={}
local previous_visible={}
local frame=0
local busy=false
local buttons={}
for i,tag in ipairs({':PORTA',':PORTB'}) do for _,f in pairs(machine.ioport.ports[tag].fields) do if f.mask==4 then buttons[i]=f end end end
local function visible_points()
 local result={}
 for at=0x5c00000,0x5c04000-32,32 do
  local ctrl=m:read_u16(at)
  if ctrl&0x8000~=0 then break end
  local palette=m:read_u16(at+6)
  local i=palette==m:read_u16(players[1]+0x18) and 1 or palette==m:read_u16(players[2]+0x18) and 2
  local size=m:read_u16(at+10)
  local anchors={[0x528]={20/39,24/39},[0x320]={14/23,16/31},[0x518]={20/39,12/23}}
  local anchor=anchors[size]
  if i and screen.width==352 and ctrl&15==2 and anchor then
   local ax,ay=m:read_i16(at+12),m:read_i16(at+14)
   local bx,by=m:read_i16(at+16),m:read_i16(at+18)
   local dx,dy=m:read_i16(at+24),m:read_i16(at+26)
   result[i]={x=math.floor(ax+(bx-ax)*anchor[1]+(dx-ax)*anchor[2]),y=math.floor(ay+(by-ay)*anchor[1]+(dy-ay)*anchor[2])}
  end
 end
 return result
end
local function quad(p)
 local x,y=m:read_i32(p)/65536,m:read_i32(p+4)/65536
 local vertices={}
 for i=0,3 do vertices[i+1]={x=x+m:read_i32(p+0x28+i*8)/65536,y=y+m:read_i32(p+0x2c+i*8)/65536} end
 return vertices
end
local function intersects(pt,vertices)
 local minx,miny,maxx,maxy=math.huge,math.huge,-math.huge,-math.huge
 for _,v in ipairs(vertices) do minx=math.min(minx,v.x);miny=math.min(miny,v.y);maxx=math.max(maxx,v.x);maxy=math.max(maxy,v.y) end
 if maxx<pt.x-1 or minx>pt.x+1 or maxy<pt.y-1 or miny>pt.y+1 then return false end
 for i,a in ipairs(vertices) do
  local b=vertices[i%4+1];local nx,ny=a.y-b.y,b.x-a.x
  local lo,hi=math.huge,-math.huge
  for _,v in ipairs(vertices) do local v=v.x*nx+v.y*ny;lo=math.min(lo,v);hi=math.max(hi,v) end
  local q=pt.x*nx+pt.y*ny;local radius=math.abs(nx)+math.abs(ny)
  if q+radius<lo or q-radius>hi then return false end
 end
 return true
end
local function full_overlap(a,b)
 for _,poly in ipairs({a,b}) do for i,v in ipairs(poly) do
 local w=poly[i%4+1];local nx,ny=v.y-w.y,w.x-v.x
 local al,ah,bl,bh=math.huge,-math.huge,math.huge,-math.huge
 for _,q in ipairs(a) do local z=q.x*nx+q.y*ny;al=math.min(al,z);ah=math.max(ah,z) end
 for _,q in ipairs(b) do local z=q.x*nx+q.y*ny;bl=math.min(bl,z);bh=math.max(bh,z) end
 if ah<bl or bh<al then return false end
 end end
 return true
end
for i,p in ipairs(players) do
 local stat=p+0x18c
 taps[#taps+1]=m:install_read_tap(stat+0x68,stat+0x6f,'Cotton Boomerang native received-contact cache',function(at,d,mask)
  if busy then return end
  local pc=r.CURPC.value
  local first=pc==0x606cce4 or pc==0x606da70;local second=pc==0x606da96
  if pc==0x606ccee or pc==0x606da7a or pc==0x606da9e then return cache[i] end
  if not first and not second then return end
  busy=true
  local other=pc==0x606da70 and r.R12.value or r.R11.value
  local object=m:read_u32(other+12)
  cache[i]=nil;suppress[i]=nil
  if object<0x6000000 or object>=0x6100000 or object==p or (m:read_u32(object+0x18c)~=0x40000 and m:read_u32(object+0x18c)~=0x50000) or m:read_i16(object+0x1b8)<=0 then busy=false;return end
  local pt=core[i]
  local skip=opt.small and pt and not intersects(pt,quad(object)) or guard[i] and frame<guard[i]
  if not skip and opt.auto and (opt.small and pt or full_overlap(quad(p),quad(object))) and m:read_u32(stat+12)&6==0 and not failed[i] and m:read_u8(stocks[i])>0 then
   pending[i]=pending[i] or {frame=frame,stock=m:read_u8(stocks[i]),damage=m:read_u32(object+0x1b8),object=other,index=m:read_u16(other+0x2c)}
   skip=true
  end
  suppress[i]=skip
  if skip and m:read_u32(stat+12)&1==0 then
   cache[i]=other
   local stamp=first and r.R6.value or r.R2.value
   busy=false
   return ((stamp&65535)<<16)|(d&65535)
  end
  busy=false
 end)
end
for i,at in ipairs(mirrors) do
 taps[#taps+1]=m:install_write_tap(at&~3,(at&~3)+3,'Native change consumption',function(_,d,mask)
  if r.CURPC.value==0x6086504 and pending[i] and mask&0xffff0000~=0 and (d>>16)&65535==pending[i].stock-1 then pending[i].accepted=true end
 end)
end
-- Keep the outgoing attack path intact while discarding only received damage.
for i,p in ipairs(players) do
 taps[#taps+1]=m:install_write_tap(p+0x1c0,p+0x1c3,'Received collision damage during native attacks',function(_,d)
  local pc=r.CURPC.value
  if suppress[i] and pc>=0x606d100 and pc<=0x606d3e0 then return 0 end
 end)
end
-- Deliver a rejected contact through the native collision-finalisation message (5).
taps[#taps+1]=m:install_read_tap(0x60ca000,0x60d3003,'Cotton Boomerang rejected native damage',function(_,d)
 if busy or r.CURPC.value~=0x607d304 or r.R5.value~=0 then return end
 for i,p in ipairs(players) do local event=failed[i]
  if d==p and type(event)=='table' then
   busy=true;m:write_u32(p+0x1c0,event.damage);m:write_u32(p+0x1c4,event.object);m:write_u16(p+0x1c8,event.index);m:write_u16(p+0xdf0,13)
   r.R5.value=5;m:write_u32(r.R15.value+4,5);m:write_u32(r.R15.value+12,0);failed[i]='delivered';busy=false
  end
 end
end)
_G.stg_cottonbm={options=opt,taps=taps,points=points,core=core,pending=pending,guard=guard,failed=failed}
emu.register_frame_done(function()
 frame=frame+1
 local visible=previous_visible
 previous_visible=visible_points()
 for i,p in ipairs(players) do
  local event=pending[i]
  if event then
   local age=frame-event.frame
   local stock=m:read_u8(stocks[i])
   if event.accepted then
    guard[i]=frame+30;pending[i]=nil;buttons[i]:clear_value()
   elseif age>=8 then
    failed[i]=event;pending[i]=nil;buttons[i]:clear_value()
   else buttons[i]:set_value((age>=2 and age<=3) and 1 or 0) end
  end
  if failed[i] then if m:read_i16(p+0x1ac)<=0 then failed[i]=nil elseif m:read_u32(p+0x198)&6~=0 then failed[i]='reacted' elseif failed[i]=='reacted' then failed[i]=nil end end
  points[i]=nil;core[i]=visible[i]
  if visible[i] and m:read_u32(p+0x68)==p and m:read_i16(p+0x1ac)>0 then
   local pt=core[i];local x,y=pt.x+176,pt.y+112
   if x>=0 and x<352 and y>=0 and y<224 then points[i]={x=math.floor(x),y=math.floor(y)};if opt.dot then draw(screen,x,y,i-1) end end
  end
 end
end)

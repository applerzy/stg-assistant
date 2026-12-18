-- Cotton 2 (ST-V). Incoming body contacts are refined before native response.
if _G.stg_cotton2 then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local m,r=cpu.spaces.program,cpu.state
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local players={0x60e5030,0x60e7300}
local taps,points,core,pending,guard,failed,cache={},{},{},{},{},{},{}
local stocks={0x60e4617,0x60e4dfb}
local suppress={}
local previous_visible={}
local frame=0
local busy=false
local buttons={}
for i,tag in ipairs({':PORTA',':PORTB'}) do for _,f in pairs(machine.ioport.ports[tag].fields) do if f.mask==4 then buttons[i]=f end end end
local function point(p)return {x=m:read_i32(p)/65536,y=m:read_i32(p+4)/65536+9} end
local function visible_points()
 local result={}
 for at=0x5c00000,0x5c04000-32,32 do
  local ctrl=m:read_u16(at)
  if ctrl&0x8000~=0 then break end
  local palette=m:read_u16(at+6)
  local i=palette==m:read_u16(players[1]+0x18) and 1 or palette==m:read_u16(players[2]+0x18) and 2
  if i and m:read_u16(players[i]+0xce0)==6 and ctrl&15==2 and m:read_u16(at+10)==0x528 then
   local ax,ay=m:read_i16(at+12),m:read_i16(at+14)
   local bx,by=m:read_i16(at+16),m:read_i16(at+18)
   local dx,dy=m:read_i16(at+24),m:read_i16(at+26)
   result[i]={x=math.floor(ax+(bx-ax)*20/39+(dx-ax)*24/39),y=math.floor(ay+(by-ay)*20/39+(dy-ay)*24/39)}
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
for i,p in ipairs(players) do
 local stat=p+0x150
 taps[#taps+1]=m:install_read_tap(stat+0x68,stat+0x6f,'Cotton 2 native received-contact cache',function(at,d,mask)
  if busy then return end
  local pc=r.CURPC.value
  local first=pc==0x607e2a2;local second=pc==0x607e2d2
  if pc==0x607e2ac or pc==0x607e2da then return cache[i] end
  if not first and not second then return end
  busy=true
  local other=first and r.R11.value or r.R12.value
  local object=m:read_u32(other+8)
  cache[i]=nil;suppress[i]=nil
  if object<0x6000000 or object>=0x6100000 or object==p or (m:read_u32(object+0x150)~=0x40000 and m:read_u32(object+0x150)~=0x50000) or m:read_i16(object+0x17c)<=0 then busy=false;return end
  local pt=core[i] or point(p)
  local skip=opt.small and not intersects(pt,quad(object)) or guard[i] and frame<guard[i]
  if not skip and opt.auto and m:read_u32(stat+12)&6==0 and not failed[i] and m:read_u8(stocks[i])>0 then
   pending[i]=pending[i] or {frame=frame,stock=m:read_u8(stocks[i]),damage=m:read_u32(object+0x17c),object=other,index=m:read_u16(other+0x28)}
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
for i,at in ipairs(stocks) do
 taps[#taps+1]=m:install_write_tap(at&~3,at,'Cotton 2 native magic acceptance',function(_,d,mask)
  if r.CURPC.value==0x6086b42 and mask&65535~=0 and pending[i] and d&65535==pending[i].stock-1 then pending[i].accepted=true end
 end)
end
for i,p in ipairs(players) do
 taps[#taps+1]=m:install_write_tap(p+0x184,p+0x187,'Cotton 2 received damage during native attacks',function(_,d)
  local pc=r.CURPC.value
  if suppress[i] and pc>=0x607e5f8 and pc<=0x607e7f4 then return 0 end
 end)
end
-- Rejected input returns the saved received-contact message through the game's
-- actor dispatcher, so native HP loss, reaction and death all run together.
taps[#taps+1]=m:install_read_tap(0x60dc2fc,0x60dffff,'Cotton 2 deferred native damage dispatch',function(_,d)
 if busy or r.CURPC.value~=0x608ca90 then return end
 for i,p in ipairs(players) do
  local event=failed[i]
  if d==p and type(event)=='table' and r.R5.value==(event.stage==1 and 1 or 0) then
   busy=true
   local sp=r.R15.value
   m:write_u32(p+0x184,event.damage);m:write_u32(p+0x188,event.object)
   m:write_u16(p+0x18c,event.index)
   m:write_u32(sp+0x0c,event.stage==1 and 4 or 0);m:write_u32(sp+8,event.object)
   r.R5.value=5
   if event.stage==1 then failed[i]='delivered' else event.stage=1 end
   busy=false
  end
 end
end)
_G.stg_cotton2={options=opt,taps=taps,points=points,core=core,pending=pending,guard=guard,failed=failed}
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
   elseif age>=18 then
    failed[i]=event;pending[i]=nil;buttons[i]:clear_value()
   else buttons[i]:set_value((age>=2 and age<=11) and 1 or 0) end
  end
  if failed[i] then if m:read_u32(p+0x15c)&6~=0 then failed[i]='reacted' elseif failed[i]=='reacted' then failed[i]=nil end end
  points[i]=nil;core[i]=visible[i] or core[i] or point(p)
  if visible[i] and m:read_u32(p+0x68)==p and m:read_i16(p+0x170)>0 then
   local pt=core[i];local x,y=pt.x+176,pt.y+112
   if x>=0 and x<352 and y>=0 and y<224 then points[i]={x=math.floor(x),y=math.floor(y)};if opt.dot then draw(screen,x,y,i-1) end end
  else failed[i]=nil end
 end
end)

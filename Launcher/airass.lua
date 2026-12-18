-- Air Assault: change incoming player rectangles at the native contact checks.
if _G.stg_airass then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]');local json=require('json')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'r'));local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local players={0xe39c0,0xe3a40};local taps,buttons,pending,points,retry={},{},{},{},{};local busy=false;local frame=0
local stats={auto={0,0},accepted={0,0},failed={0,0},small=0}
local function tap(kind,a,b,name,fn)
 local function cb(at,d,mask)if busy then return end;busy=true;local r=fn(at,d,mask);busy=false;return r end
 taps[#taps+1]=kind=='r' and mem:install_read_tap(a,b,name,cb) or mem:install_write_tap(a,b,name,cb)
end
-- Only native hostile projectiles (actor bit 8), identified while drawing.
-- Sort output records immediately before the hardware copies its sprite buffer.
-- Restore the output RAM at the next native list rebuild; actor RAM never moves.
local selected,undo={},{}
tap('w',0xf8000,0xf8fff,'Air Assault hostile projectile video ownership',function(at,d)
 if at==0xf8000 then
  for _,v in ipairs(undo) do mem:write_u16(v[1],v[2]) end;undo={};selected={}
 end
 if pc.value==0x91a7f then
  local p=(cpu.state.SS.value<<4)+cpu.state.BP.value
  if mem:read_u16(p+0x34)&8~=0 then selected[(at-0xf8000)//8]=true end
 end
end)
local io=cpu.spaces.io
taps[#taps+1]=io:install_write_tap(0xb0,0xb1,'Air Assault hardware sprite latch',function()
 if busy then return end;busy=true
 local last=-1;for n in pairs(selected) do if n>last then last=n end end
 if last>=0 then
  local values,order={},{}
  for n=0,last do values[n]={};for j=0,3 do values[n][j]=mem:read_u16(0xf8000+n*8+j*2) end;if selected[n] then order[#order+1]=n end end
  for n=0,last do if not selected[n] then order[#order+1]=n end end
  for i,n in ipairs(order) do for j=0,3 do local a=0xf8000+(i-1)*8+j*2;local old=mem:read_u16(a);local v=values[n][j]
   if old~=v then undo[#undo+1]={a,old};mem:write_u16(a,v) end
  end end
  stats.video=(stats.video or 0)+1
 end
 busy=false
end)
if opt.small then tap('r',0xecac0,0xef4b7,'Air Assault harmful incoming player geometry',function(at,d)
 local p=pc.value;local field=({[0x827db]=4,[0x827e1]=2,[0x827e7]=8,[0x827ed]=6,[0x82800]=4,[0x82806]=2,[0x8280c]=8,[0x82812]=6,
 [0x82895]=4,[0x8289b]=2,[0x828a1]=8,[0x828a7]=6,[0x828ba]=4,[0x828c0]=2,[0x828c6]=8,[0x828cc]=6})[p]
 if not field then return end
 local source=(cpu.state.SS.value<<4)+cpu.state.BP.value
 -- Native bit 4 takes the pickup path, which must keep its original envelope.
 local flags=mem:read_u16(source+0x34)
 if flags&4~=0 or flags&0x108==0 then return end
 local owner=mem:read_u16(at-field)
 if owner~=0x39c0 and owner~=0x3a40 then return end
 local player=0xe0000+owner;local axis=field<=4 and 0x16 or 0x18
 stats.small=stats.small+1
 return (mem:read_u16(player+axis)+((field==2 or field==6) and -128 or 128))&0xffff
end) end
for i,p in ipairs(players) do
 for _,b in pairs(manager.machine.ioport.ports[':P1_P2'].fields) do if b.mask==(i==1 and 0x40 or 0x4000) then buttons[i]=b end end
 assert(buttons[i],'Air Assault native B missing')
 if opt.auto then tap('r',p+0x34,p+0x35,'Air Assault native received-hit handling',function(at,d)
  if pc.value~=0x80b98 or d&1==0 then return end
  if pending[i] then mem:write_u16(p+0x34,d&~1);return d&~1 end
  if mem:read_u8(p+0x62)==0 or mem:read_u16(p+0x60)&1~=0 or frame<(retry[i] or 0) then return end
  pending[i]={stock=mem:read_u8(p+0x62),deadline=frame+4};stats.auto[i]=stats.auto[i]+1
  buttons[i]:set_value(1);mem:write_u16(p+0x34,d&~1);return d&~1
 end) end
end
_G.stg_airass={players=players,taps=taps,points=points,pending=pending,stats=stats,options=opt,buttons=buttons}
emu.register_frame_done(function()
 frame=frame+1;busy=true
 for i,p in ipairs(players) do
  local q=pending[i]
  if q then
   if not q.accepted and mem:read_u8(p+0x62)<q.stock then q.accepted=true;stats.accepted[i]=stats.accepted[i]+1;buttons[i]:clear_value() end
   if q.accepted then if mem:read_u16(p+0x60)&1==0 then pending[i]=nil end
   elseif frame>=q.deadline then buttons[i]:clear_value();pending[i]=nil;retry[i]=frame+30;stats.failed[i]=stats.failed[i]+1;mem:write_u16(p+0x34,mem:read_u16(p+0x34)|1) end
  end
  points[i]=nil
  if mem:read_u16(p+0x60)&2~=0 and mem:read_u16(p+0x60)&0x28==0 then
   local x=mem:read_i16(p+0x18)/64-(opt.small and 0 or 5)
   local y=mem:read_i16(p+0x16)/64-(opt.small and 0 or 0.5)
   if x>=0 and y>=0 and x<screen.width and y<screen.height then points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end end
  end
 end
 busy=false
end)

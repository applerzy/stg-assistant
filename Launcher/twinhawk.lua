-- Twin Hawk: retain native pickup/shot geometry and trigger the native double-B bomb.
if _G.stg_twinhawk then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]');local json=require('json')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'r'));local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC or cpu.state.PC
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local ctrl=emu.item(manager.machine.devices[':spritegen'].items['0/m_spritectrl'])
local players={0xf016a4,0xf01864};local stocks={0xf01662,0xf01692};local lives={0xf01660,0xf01690}
local taps,buttons,pending,points,retry,contacts={},{},{},{},{},{};local frame=0;local busy=false
local stats={small={0,0},auto={0,0},accepted={0,0},bomb={0,0},failed={0,0}}
local function tap(kind,a,b,name,fn)
 local function cb(at,d,mask)if busy then return end;busy=true;local r=fn(at,d,mask);busy=false;return r end
 taps[#taps+1]=kind=='r' and mem:install_read_tap(a,b,name,cb) or mem:install_write_tap(a,b,name,cb)
end
for i,p in ipairs(players) do
 for _,button in pairs(manager.machine.ioport.ports[i==1 and ':IN0' or ':IN1'].fields) do if button.mask==32 then buttons[i]=button end end
 assert(buttons[i],'Native helper input missing')
 tap('r',p+0xa,p+0x11,'Twin Hawk incoming radii',function(a,d)
  if cpu.state.A0.value~=p or pc.value<0xb284 or pc.value>=0xb306 then return end
  contacts[i]={other=cpu.state.A1.value,frame=frame}
  if opt.small then stats.small[i]=stats.small[i]+1
   if a==p+0xa then return 0x80 elseif a==p+0xc then return 0x100 else return 0x140 end
  end
 end)
 if opt.auto then tap('w',p+8,p+9,'Twin Hawk received enemy bullet',function(a,d,mask)
  if pc.value~=0xb0e2 and pc.value~=0xb1ec or mask&0xff00==0 or d&0x4000==0 then return end
  if pending[i] then return d&~0x4000 end
  if frame<(retry[i] or 0) or mem:read_u16(stocks[i])==0 or mem:read_u16(0xf016a2)~=0 then return end
  for j in pairs(pending) do if j~=i then return end end
  pending[i]={stock=mem:read_u16(stocks[i]),deadline=frame+4,hit=d};buttons[i]:set_value(1);stats.auto[i]=stats.auto[i]+1
  return d&~0x4000
 end) end
end
_G.stg_twinhawk={players=players,stocks=stocks,lives=lives,taps=taps,pending=pending,points=points,contacts=contacts,stats=stats,options=opt}
-- Native hostile bullets occupy slots 96..114, ahead of player cells 115..122.
-- Their existing X1-001 priority already keeps bullets visible over both planes.
emu.register_frame_done(function()
 frame=frame+1;busy=true
 for i,p in ipairs(players) do
  local q=pending[i]
  if q then
   local bomb_active=mem:read_u16(0xf016a2)~=0
   if not q.accepted and mem:read_u16(stocks[i])<q.stock then
    q.accepted=true;q.release=frame+2;q.deadline=frame+16;stats.accepted[i]=stats.accepted[i]+1;buttons[i]:set_value(0)
   end
   if q.accepted and not q.bomb then
    if frame>=q.release then buttons[i]:set_value(1) end
    if bomb_active then q.bomb=true;stats.bomb[i]=stats.bomb[i]+1;buttons[i]:clear_value() end
   end
   if q.bomb then if not bomb_active then pending[i]=nil end
   elseif frame>=q.deadline then
    pending[i]=nil;retry[i]=frame+30;buttons[i]:clear_value();stats.failed[i]=stats.failed[i]+1
    mem:write_u16(p+8,mem:read_u16(p+8)|0x4000)
   end
  end
  points[i]=nil
  if mem:read_u16(p+8)&0xc000==0x8000 then
   local offset=mem:read_u16(p+0x3e);local flip=ctrl:read(0)&0x40~=0;local x,y=0,0
   -- Project the four native body cells through X1-001's flip and visible crop.
   for n=0,3 do
    local sx=mem:read_u16(0xf00a04+offset+n*2);sx=(sx&255)-(sx&256)
    local sy=mem:read_u16(0xf001c4+offset+n*2)&255
    if flip then sy=272-sy end
    x=x+sx+8;y=y+256-((sy+(flip and -18 or 14))&255)-16+8
   end
   x=x/4-0.5;y=y/4
   if x>=0 and y>=0 and x<screen.width and y<screen.height then points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end end
  end
 end
 busy=false
end)

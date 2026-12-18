-- Asuka: incoming contact tables only; pickup and outgoing attack tables stay native.
if _G.stg_batch7 then return end
local json=require('json');local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local function read(p)local f=assert(io.open(p,'rb'));local v=json.parse(f:read('*a'));f:close();return v end
local cfg=assert(read(folder..'/batch7.json')[emu.romname()]);local opt=read(assert(os.getenv('STG_OPTIONS')))
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC or cpu.state.PC
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local taps,points,pending,buttons,contacts,retry,projectiles={},{},{},{},{},{},{};local frame=0;local busy=false
local stats={small={0,0},auto={0,0},accepted={0,0},failed={0,0}}
local function tap(kind,a,b,name,fn)
 local function cb(at,d,mask)if busy then return end;busy=true;local v=fn(at,d,mask);busy=false;return v end
 taps[#taps+1]=kind=='r' and mem:install_read_tap(a,b,name,cb) or mem:install_write_tap(a,b,name,cb)
end
local function stock(i)return mem:read_u16(cfg.stock[i]) end
for i,p in ipairs(cfg.players) do
 if opt.auto then
  for _,f in pairs(assert(manager.machine.ioport.ports[cfg.ports[i]]).fields) do if f.mask==32 then buttons[i]=f end end
  assert(buttons[i],'Native bomb input unavailable')
  tap('r',cfg.inv[i],cfg.inv[i]+1,'Asuka received hit',function(a,d)
   if pc.value~=cfg.hit_pc[i] or d~=0 then return end
   if pending[i] then return 1 end
   if stock(i)==0 or mem:read_u16(cfg.bomb_busy[i])~=0 or frame<(retry[i] or 0) then return end
   pending[i]={stock=stock(i),deadline=frame+4,hit=mem:read_u16(cpu.state.A6.value+6),health=mem:read_i16(p+0x7e)-mem:read_u16(cpu.state.A0.value+0x62)};buttons[i]:set_value(1);stats.auto[i]=stats.auto[i]+1
   return 1
  end)
 end
end
tap('r',0x1ff5e,0x1ff69,'Asuka received rectangle',function(a,d)
 local i
 for n,p in ipairs(cfg.players) do if cpu.state.A1.value==p then i=n end end
 if not i or mem:read_u32(cpu.state.A6.value+4)&0xc00==0 or mem:read_u16(cpu.state.A0.value+0x62)==0 or mem:read_u16(cpu.state.A0.value+0x5a)==1 then return end
 local other=cpu.state.A0.value;local rect=mem:read_u32(other+0x1c)
 if mem:read_u16(rect)==1 and mem:read_u16(rect+6)<=8 and mem:read_u16(rect+8)<=8 then projectiles[other]=true end
 if mem:read_u16(cpu.state.A0.value+0x38)~=0 then contacts[i]={other=cpu.state.A0.value,descriptor=cpu.state.A6.value,frame=frame} end
 if not opt.small then return end
 if pc.value<0x15938 or pc.value>=0x15b50 then return end
 if a==0x1ff60 then stats.small[i]=stats.small[i]+1;return cfg.centre[1]&0xffff
 elseif a==0x1ff62 then return cfg.centre[2]&0xffff
 elseif a==0x1ff64 then return 5
 elseif a==0x1ff66 then return 3 end
end)
_G.stg_batch7={config=cfg,options=opt,taps=taps,points=points,pending=pending,contacts=contacts,stats=stats,stock=stock}
-- Only hostile projectile video records move ahead of the player records.
-- The CPU's sprite RAM and every other sprite's relative order stay native.
local video=emu.item(assert(manager.machine.devices[':pc090oj'].items['0/m_ram_buffered']))
local undo={}
local function restore_video()for _,v in ipairs(undo) do video:write(v[1],v[2]) end;undo={} end
emu.register_frame_done(function()
 restore_video()
 coroutine.wrap(function()
  local delay=screen:time_until_pos(0)-0.0000001
  if delay<=0 or not emu.wait(delay) then return end
  local selected={};local last=31
  for p in pairs(projectiles) do local rect=mem:read_u32(p+0x1c)
   if mem:read_u16(p+0x38)~=0 and mem:read_u16(p+0x62)>0 and mem:read_u16(rect)==1 and mem:read_u16(rect+6)<=8 and mem:read_u16(rect+8)<=8 then
   local t=mem:read_u32(p+2);local first=mem:read_u16(t+6);local count=mem:read_u16(t+4)
   for n=first,first+count-1 do if n>=40 and n<256 then selected[n]=true;last=math.max(last,n) end end
  end end
  if last<40 then return end
  local order={};for n=32,last do if selected[n] then order[#order+1]=n end end
  for n=32,last do if not selected[n] then order[#order+1]=n end end
  local values={};for n=32,last do for j=0,3 do values[n*4+j]=video:read(n*4+j) end end
  for i,n in ipairs(order) do local at=(31+i)*4
   for j=0,3 do local v=values[n*4+j];if video:read(at+j)~=v then undo[#undo+1]={at+j,video:read(at+j)};video:write(at+j,v) end end
  end
 end)()
end)
emu.register_frame_done(function()
 frame=frame+1;busy=true
 for i,p in ipairs(cfg.players) do
  local q=pending[i]
  if q then
   if not q.accepted and stock(i)<q.stock then q.accepted=true;stats.accepted[i]=stats.accepted[i]+1;buttons[i]:clear_value() end
   if q.accepted then
    if mem:read_u16(cfg.bomb_busy[i])==0 then pending[i]=nil end
   elseif frame>=q.deadline then
    pending[i]=nil;retry[i]=frame+30;buttons[i]:clear_value();stats.failed[i]=stats.failed[i]+1
    -- Replay the exact native health subtraction deferred by the input bridge.
    mem:write_u16(p+0x7c,q.hit);mem:write_u16(p+0x7e,q.health&0xffff)
    if q.health<=0 then mem:write_u16(p,0) end
   end
  end
  points[i]=nil
  if mem:read_u16(p)~=0 and mem:read_u16(p+0x7c)==0 then
   local t=mem:read_u32(p+0x1c);local cx=mem:read_i16(p+0x14)+(opt.small and cfg.centre[1] or mem:read_i16(t+2))
   local cy=mem:read_i16(p+0x16)+(opt.small and cfg.centre[2] or mem:read_i16(t+4))
   local x,y=cy,cx-8
   if mem:read_u16(0xd01bfe)&1==0 then x=320-cy;y=248-cx end
   if x>=0 and y>=0 and x<screen.width and y<screen.height then points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end end
  end
 end
 busy=false
end)

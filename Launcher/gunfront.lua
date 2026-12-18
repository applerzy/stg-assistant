-- Gun Frontier's native received collision is already a point.
if _G.stg_gunfront then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]');local json=require('json')
local f=assert(io.open(os.getenv('STG_OPTIONS')));local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC
local players={0x107be2,0x107c20};local points,taps,pending,buttons,replay,protected_until={},{},{},{},{},{};local frame=0;local busy=false
local stats={requests={0,0},accepted={0,0},failed={0,0}}
for i=1,2 do for _,v in pairs(manager.machine.ioport.ports[':IN'..(i-1)].fields) do if v.mask==32 then buttons[i]=v end end end
local function stock(p)return mem:read_u16(p+0x22)+64*mem:read_u16(p+0x24) end
-- The dedicated native enemy projectile pool renders after the players.
-- Use their existing front queue (40), retaining all other queue entries.
for a=0x10c1dc,0x10c878,0x24 do
 taps[#taps+1]=mem:install_read_tap(a+0x1e,a+0x1f,'Gun Frontier hostile projectile visibility',function(at,d)
  if pc.value~=0x5a40a and pc.value~=0x5a42e then return end
  local p=cpu.state.A6.value;if at~=p+0x1e then return end
  local collider=mem:read_u32(p+0x1a)
  if collider>=0x108e8e and collider<0x10918e then return 40 end
 end)
end
for i,p in ipairs(players) do local collider=i==1 and 0x10833e or 0x10834e
 taps[#taps+1]=mem:install_read_tap(collider+4,collider+5,'Gun Frontier native emergency bomb',function(at,d)
  if busy or pc.value~=0x1a884 then return end
  if opt.auto and frame<(protected_until[i] or 0) then return 0 end
  if replay[i] then local hit=replay[i];replay[i]=nil;return d|hit end
  busy=true
  local q=pending[i]
  if q and stock(p)<q.stock and mem:read_i8(0x107d26)>=0 then stats.accepted[i]=stats.accepted[i]+1;protected_until[i]=q.frame+30;pending[i]=nil;buttons[i]:clear_value()
  elseif q then
   if frame-q.frame<=3 then busy=false;return 0 end
   stats.failed[i]=stats.failed[i]+1;pending[i]=nil;buttons[i]:clear_value();busy=false;return d|q.hit
  elseif d~=0 and opt.auto and mem:read_u16(p+6)==0 and stock(p)>0 and mem:read_i8(0x107d26)<0 then
   pending[i]={frame=frame,stock=stock(p),hit=d};stats.requests[i]=stats.requests[i]+1;buttons[i]:set_value(1);busy=false;return 0
  end
  busy=false;if opt.auto and frame<(protected_until[i] or 0) then return 0 end
 end)
end
local items=manager.machine.devices[':'].items
local flip=emu.item(assert(items['0/m_sprites_flipscreen']));local sx=emu.item(assert(items['0/m_sprites_master_scrollx']));local sy=emu.item(assert(items['0/m_sprites_master_scrolly']))
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
_G.stg_gunfront={options=opt,stats=stats,taps=taps,points=points,pending=pending,protected_until=protected_until}
emu.register_frame_done(function()
 frame=frame+1;points[1]=nil;points[2]=nil
 for i,p in ipairs(players) do
  local q=pending[i]
  if q then
   if stock(p)<q.stock and mem:read_i8(0x107d26)>=0 then stats.accepted[i]=stats.accepted[i]+1;protected_until[i]=q.frame+30;pending[i]=nil;buttons[i]:clear_value()
   elseif frame-q.frame>3 then stats.failed[i]=stats.failed[i]+1;pending[i]=nil;replay[i]=q.hit;buttons[i]:clear_value() end
  end
  if mem:read_i16(p)>=0 and mem:read_u16(p+6)<=180 then
   local mx,my=sx:read(0),sy:read(0);if mx>=0x80000000 then mx=mx-0x100000000 end;if my>=0x80000000 then my=my-0x100000000 end
   -- The game's three native sprite emitters subtract this camera offset.
   local x,y=mem:read_i16(p+8),mem:read_i16(p+0xc)-mem:read_i16(0x107b2a)
   if flip:read(0)~=0 then x,y=319-(x+mx+3-96),255-(y+my)-16 else x,y=x+mx-3-96,y+my-16 end
   if x>=0 and x<screen.width and y>=0 and y<screen.height then points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end end
  end
 end
end)

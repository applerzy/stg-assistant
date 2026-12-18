-- Ashura: contract only the player's contribution to native incoming envelopes.
if _G.stg_ashura then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]');local json=require('json')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'r'));local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC or cpu.state.PC
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local players={0x60089a,0x6008da};local stocks={0x6019e6,0x6019e8};local lives={0x6019e2,0x6019e4}
local graphics={0x410000,0x410060};local taps,points,pending,buttons,retry={},{},{},{},{};local busy=false;local frame=0
local stats={auto={0,0},accepted={0,0},failed={0,0}}
-- Native bullet, body, and large-attack envelopes: remove 9/6 pixels per side
-- from the player's 24x16 box, moving its X centre from +28 to the body core +24.
local ranges={{0x7252,0x18,0x1d},{0x7256,0x10,0x16},{0x725a,0x50,0x43},{0x725e,0x40,0x3a},
 {0x7778,0x30,0x35},{0x777c,0x28,0x2e},{0x7780,0x48,0x3b},{0x7784,0x38,0x32},
 {0x7ea0,0x16,0x1b},{0x7ea4,0x1e,0x24},{0x7ea8,0x6e,0x61},{0x7eac,0x4e,0x48},
 {0x7eb2,0x3b,0x40},{0x7eb6,0xe,0x14},{0x7eba,0x5b,0x4e},{0x7ebe,0x5b,0x55}}
if opt.small then for _,p in ipairs(ranges) do assert(mem:read_u16(p[1])==p[2],'Unexpected Ashura collision operand');mem:write_direct_u16(p[1],p[3]) end end
local function tap(kind,a,b,name,fn)
 local function cb(at,d,mask)if busy then return end;busy=true;local r=fn(at,d,mask);busy=false;return r end
 taps[#taps+1]=kind=='r' and mem:install_read_tap(a,b,name,cb) or mem:install_write_tap(a,b,name,cb)
end
for i,p in ipairs(players) do
 for _,button in pairs(manager.machine.ioport.ports[i==1 and ':IN0' or ':IN1'].fields) do if button.mask==32 then buttons[i]=button end end
 assert(buttons[i],'Native Ashura bomb input missing')
 if opt.auto then tap('w',p,p+1,'Ashura received hit',function(a,d)
  if d~=2 or (pc.value~=0x727e and pc.value~=0x7796 and pc.value~=0x7ee8) then return end
  if pending[i] then return 1 end
  if mem:read_u16(stocks[i])==0 or mem:read_u16(0x60125a)==1 or frame<(retry[i] or 0) then return end
  pending[i]={stock=mem:read_u16(stocks[i]),deadline=frame+4};buttons[i]:set_value(1);stats.auto[i]=stats.auto[i]+1;return 1
 end) end
end
local video=assert(manager.machine.devices[':tc0180vcu']);local control=emu.item(assert(video.items['0/m_video_control']))
local sprites=emu.item(assert(cpu.items['0/:tc0180vcu:spriteram']))
local undo={};local native_values
local function native_sprite_u16(address)
 local value=native_values and native_values[(address-0x410000)//2]
 if value~=nil then return value end;return mem:read_u16(address)
end
local function restore_sprites()for _,v in ipairs(undo) do sprites:write(v[1],v[2]) end;undo={};native_values=nil end
-- The VCU rasterises before asserting IRQ4. Restore its shared display RAM
-- at the interrupt vector fetch, before the game's IRQ handler updates actors.
tap('r',0x70,0x73,'Ashura display restoration after native raster latch',function()restore_sprites()end)
emu.register_frame_done(function()
 coroutine.wrap(function()
  local delay=screen:time_until_pos(240)-0.0000001;if delay<=0 or not emu.wait(delay) then return end
  local selected={};local last=11
  for n=0,39 do if mem:read_u16(0x6012a6+n*18)==1 then selected[122+n]=true;last=122+n end end
  if last<122 then return end
  local values={};for a=0,(last+1)*8-1 do values[a]=sprites:read(a) end
  native_values=values
  local order={};for n=0,last do if selected[n] then order[#order+1]=n end end
  for n=0,last do if not selected[n] then order[#order+1]=n end end
  for i,n in ipairs(order) do local at=(i-1)*8
   for j=0,7 do local v=values[n*8+j];if sprites:read(at+j)~=v then undo[#undo+1]={at+j,sprites:read(at+j)};sprites:write(at+j,v) end end
  end
 end)()
end)
_G.stg_ashura={players=players,stocks=stocks,lives=lives,graphics=graphics,taps=taps,points=points,pending=pending,stats=stats,options=opt,native_sprite_u16=native_sprite_u16}
emu.register_frame_done(function()
 frame=frame+1;busy=true
 for i,p in ipairs(players) do
  local q=pending[i]
  if q then
   if not q.accepted and mem:read_u16(stocks[i])<q.stock then q.accepted=true;buttons[i]:clear_value();stats.accepted[i]=stats.accepted[i]+1 end
   if q.accepted then if mem:read_u16(0x60125a)~=1 then pending[i]=nil end
   elseif frame>=q.deadline then pending[i]=nil;retry[i]=frame+30;buttons[i]:clear_value();stats.failed[i]=stats.failed[i]+1;mem:write_u16(p,2) end
  end
  points[i]=nil
  if mem:read_u16(p)==1 and mem:read_u16(p+2)==2 and mem:read_u16(p+0x18)==1 and native_sprite_u16(graphics[i]+0x50)~=0 then
   local x=(native_sprite_u16(graphics[i]+0x54)+(opt.small and 24 or 28))&1023
   local y=(native_sprite_u16(graphics[i]+0x56)+16)&1023
   if x>=512 then x=x-1024 end;if y>=512 then y=y-1024 end
   if control:read(0)&0x10~=0 then x=319-x;y=255-y end;y=y-16
   if x>=0 and y>=0 and x<screen.width and y<screen.height then points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end end
  end
 end
 busy=false
end)

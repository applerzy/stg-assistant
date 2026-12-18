-- Syvalion already tests the head as a point. Keep that native core and remove
-- received damage from the trailing body; terrain response and attacks stay native.
if _G.stg_syvalion then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]');local json=require('json')
local f=assert(io.open(os.getenv('STG_OPTIONS')));local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC
local taps,points={},{};local head_hit=false;local busy=false;local stats={body_contacts=0}
if opt.small then
 taps[#taps+1]=mem:install_read_tap(0x10caf8,0x10caf9,'Syvalion first native head query',function()
  if busy or pc.value~=0x19260 then return end;busy=true
  if mem:read_u32(cpu.state.SP.value+4)==0x191d6 then head_hit=false end
  busy=false
 end)
 taps[#taps+1]=mem:install_write_tap(0x10cb02,0x10cb03,'Syvalion native head query result',function()
  if busy or pc.value~=0x19290 then return end;busy=true
  if mem:read_u32(cpu.state.SP.value+4)==0x191d6 then head_hit=true end
  busy=false
 end)
 local segmented={[0x1aa3a]=true,[0x1bbee]=true,[0x1cab6]=true}
 taps[#taps+1]=mem:install_write_tap(0x1092ee,0x1092ef,'Syvalion received damage at the native head core',function(at,d)
  if busy or d==0 then return end
  if segmented[pc.value] and cpu.state.D5.value~=0 or pc.value==0x1924e and not head_hit then
   stats.body_contacts=stats.body_contacts+1;busy=true;local previous=mem:read_u16(at);busy=false;return previous
  end
 end)
end
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
_G.stg_syvalion={options=opt,taps=taps,stats=stats,points=points}
emu.register_frame_done(function()
 points[1]=nil;points[2]=nil
 if mem:read_u8(0x1043b6)>1 and mem:read_i16(0x104322)>0 and mem:read_u16(0x104300)~=1 then
  local x,y=mem:read_i16(0x1092d6),mem:read_i16(0x1092da)
  -- Native head anchor is core-47. TC0080VCO adds (1,2) to
  -- ordinary sprite pixels; $7ce adds another 20 Y before flipping.
  if mem:read_u16(0x420800)&0x0c00~=0 then x,y=512-x,493-y else x,y=x+1,y+2 end
  y=y-48;local player=(mem:read_u8(0x1042fe)&0x40)~=0 and 1 or 0
  if x>=0 and x<screen.width and y>=0 and y<screen.height then points[player+1]={x=x,y=y};if opt.dot then draw(screen,x,y,player) end end
 end
end)

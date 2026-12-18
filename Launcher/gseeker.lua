-- Grid Seeker: keep native point collision; cap only its rolling envelope.
if _G.stg_gseeker then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]');local json=require('json')
local f=assert(io.open(os.getenv('STG_OPTIONS')));local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC
local players={0x40d276,0x40d2c6};local taps,points,pending,buttons={},{},{},{};local frame=0;local busy=false
local stats={requests={0,0},accepted={0,0},failed={0,0}}
for i=1,2 do for _,v in pairs(manager.machine.ioport.ports[':IN.0'].fields) do if v.mask==(i==1 and 2 or 32) then buttons[i]=v end end end
local queued,previous,older,visible={},{},{},{}
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')

local replay={}
for i,p in ipairs(players) do
 if opt.small then
  local at=p+4;local shift=at&2==0 and 16 or 0
  taps[#taps+1]=mem:install_read_tap(at&~3,at|3,'Grid Seeker visible received forward core',function(a,d)
   local h=pc.value
   if busy or cpu.state.A3.value~=p or not visible[i] or (h~=0x232bc and h~=0x232ca and h~=0x23346 and h~=0x23354) then return end
   busy=true;local value=visible[i].x-96+mem:read_i16(0x410832);busy=false
   return (d&~(65535<<shift))|((value&65535)<<shift)
  end)
 for _,field in ipairs({0x40,0x42}) do local at=p+field;local shift=at&2==0 and 16 or 0
  taps[#taps+1]=mem:install_read_tap(at&~3,at|3,'Grid Seeker received rolling core',function(a,d)
   if busy or cpu.state.A3.value~=p then return end
   local here=pc.value;local received=field==0x40 and (here==0x232d8 or here==0x23362) or field==0x42 and (here==0x232e4 or here==0x23370)
   if not received then return end;busy=true;local native=mem:read_i16(at);local x=mem:read_i16(p+6)
   local centre=visible[i] and (visible[i].y-16+mem:read_i16(0x410834)) or x
   local value=centre+(field==0x40 and math.min(native-x,1) or math.max(native-x,-1));busy=false
   return (d&~(0xffff<<shift))|((value&0xffff)<<shift)
  end)
 end end
 local hp=p+0xe
 -- Both native received-hit engines converge here before a life is removed.
 -- Catch the final fatal state instead of guessing the individual writer PC.
 taps[#taps+1]=mem:install_read_tap(hp,hp+3,'Grid Seeker unified fatal collision bomb',function(at,d)
  if busy or pc.value~=(i==1 and 0xbb68 or 0xbbf4) or cpu.state.A3.value~=p or d&0xffff0000~=0 then return end
  if replay[i] then replay[i]=nil;return end
  busy=true;local q=pending[i]
  if not q and opt.auto and mem:read_u16(p+0x24)>=0x10 and mem:read_u16(p+0xc)==0 then
   q={frame=frame,stock=mem:read_u16(p+0x24),hp=8,release=mem:read_u16(p+0x26)~=0};pending[i]=q;buttons[i]:set_value(q.release and 0 or 1);stats.requests[i]=stats.requests[i]+1
  end
  if q and frame-q.frame<=4 then mem:write_u16(hp,q.hp);busy=false;return (d&65535)|(q.hp<<16) end
  busy=false
 end)
end
-- Capture the aircraft's actual native draw call, excluding pods and shadows.
taps[#taps+1]=mem:install_read_tap(0x40d080,0x40d083,'Grid Seeker visible body core',function(at,d)
 if busy or pc.value~=0x54f6 then return end;busy=true
 local p=cpu.state.A3.value;local i=p==players[1] and 1 or p==players[2] and 2 or nil
 if i and mem:read_u32(cpu.state.A7.value)==0xc8d0 then
  local g=cpu.state.A1.value
  queued[i]={sx=((mem:read_u16(0x600014)&4095)~2048)-2048,sy=((mem:read_u16(0x600016)&4095)~2048)-2048,x=(cpu.state.D0.value&65535)+(mem:read_u8(g+1)+1)*8,y=(cpu.state.D1.value&65535)+(mem:read_u8(g)+1)*8}
 end
 busy=false
end)
_G.stg_gseeker={visible_core=function(i)return visible[i]end,options=opt,taps=taps,points=points,stats=stats,pending=pending,players=players}
emu.register_frame_done(function()
 frame=frame+1
 -- Native game sprite banking and F3 framebuffer each retain one frame.
 -- Read the emitted control command so the dot uses the same flip as sprites.
 for _,q in pairs(queued) do q.flip=mem:read_u16(0x60032a)&0x2000~=0 end
 visible=older;older=previous;previous=queued;queued={};points[1]=nil;points[2]=nil
 for i,p in ipairs(players) do local q=pending[i]
  local core=visible[i]
  if not opt.small then core={x=mem:read_i16(p+4)-mem:read_i16(0x410832)+96,y=mem:read_i16(p+6)-mem:read_i16(0x410834)+16} end
  if core and mem:read_u16(p+0xe)>0 then
   local x=core.x+(core.sx or ((mem:read_u16(0x600014)&4095)~2048)-2048)
   local y=core.y+(core.sy or ((mem:read_u16(0x600016)&4095)~2048)-2048)
   if core.flip==true or core.flip==nil and mem:read_u16(0x60032a)&0x2000~=0 then x,y=512-x,256-y end
   x,y=x-46,y-32
   if x>=0 and x<screen.width and y>=0 and y<screen.height then points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end end
  end
  if q then
   if q.release and frame-q.frame>=2 then q.release=false;buttons[i]:set_value(1) end
   if mem:read_u16(p+0x24)<=q.stock-0x10 then stats.accepted[i]=stats.accepted[i]+1;pending[i]=nil;buttons[i]:clear_value()
   elseif frame-q.frame>4 then stats.failed[i]=stats.failed[i]+1;pending[i]=nil;replay[i]=true;buttons[i]:clear_value();busy=true;mem:write_u16(p+0xe,0);busy=false end
  end
 end
end)

-- Cotton: preserve the original magic charge and stock requirements.
if _G.stg_cotton then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]');local json=require('json')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'r'));local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua');local taps={};local busy=false;local frame=0;local retry=0;local pending
local stats={auto=0,accepted=0,failed=0,ground=0};local points={};local motion={};local player_motion;local ground
local function tap(kind,a,b,name,fn)
 local function cb(at,d,mask)if busy then return end;busy=true;local v=fn(at,d,mask);busy=false;return v end
 taps[#taps+1]=kind=='r' and mem:install_read_tap(a,b,name,cb) or mem:install_write_tap(a,b,name,cb)
end
local incoming={ [0x2149e]=true,[0x214a6]=true,[0x214ae]=true,[0x214b6]=true,
 [0x21ee4]=true,[0x21eec]=true,[0x21ef4]=true,[0x21efc]=true,
 [0x21f9c]=true,[0x21fa4]=true,[0x21fac]=true,[0x21fb4]=true }
local function centre()
 return (mem:read_u16(0x20291c)+mem:read_u16(0x20291e))/2,(mem:read_i16(0x202920)+mem:read_i16(0x202922))/2
end
local inputs={}
for player=0,1 do
 local pair={};for _,b in pairs(manager.machine.ioport.ports[player==0 and ':P1' or ':P2'].fields) do if b.mask==2 then pair.shot=b elseif b.mask==4 then pair.bomb=b end end
 assert(pair.shot and pair.bomb,'Cotton native charge inputs missing');inputs[player+1]=pair
end
local function active_player()return mem:read_u8(0x203eb8)==0 and 0 or 1 end
local function approaching()
 local p=cpu.state.A0.value
 if p<0x200260 or p>=0x201778 or mem:read_u8(p+3)~=0 then return end
 local x,y=mem:read_u16(p+0x12),mem:read_i16(p+0x14)
 local last=motion[p]
 if last and last.frame==frame then return end
 motion[p]={x=x,y=y,frame=frame}
 if pending or frame<retry or not last or frame-last.frame~=1 then return end
 if mem:read_u8(0x2028fc)~=0 or mem:read_u8(0x20299c)~=0 then return end
 -- Blue combination magic creates the game's three-hit barrier. Ordinary
 -- fire/lightning casts are attacks, and must never be treated as invincibility.
 if mem:read_u16(0x203e4c)~=2 or mem:read_u16(0x203e46)==0 or mem:read_u8(0x202944)~=2 or mem:read_u8(0x202946)~=2 or mem:read_u8(0x2028c2)==0 or mem:read_u8(0x202804)~=0 then return end
 local fairy=false
 for a=0x201cae,0x201ea2,0x64 do if mem:read_u8(a)==2 then fairy=true;break end end
 if not fairy then return end
 local cx,cy=centre();local vx,vy=x-last.x,y-last.y
 if math.abs(vx)>16 or math.abs(vy)>16 then return end
 if player_motion then vx=vx-player_motion.vx;vy=vy-player_motion.vy end
 local left=cpu.state.D0.value&0xffff;local right=cpu.state.D1.value&0xffff
 local top=cpu.state.D2.value&0xffff;if top>=0x8000 then top=top-0x10000 end
 local bottom=cpu.state.D3.value&0xffff;if bottom>=0x8000 then bottom=bottom-0x10000 end
 local radius=opt.small and 2 or (mem:read_u16(0x20291e)-mem:read_u16(0x20291c))/2
 local function interval(lo,hi,v,target,r)
  if v==0 then if lo<=target+r and hi>=target-r then return -math.huge,math.huge end;return math.huge,-math.huge end
  local a,b=(target-r-hi)/v,(target+r-lo)/v
  return math.min(a,b),math.max(a,b)
 end
 local ax,bx=interval(left,right,vx,cx,radius);local ay,by=interval(top,bottom,vy,cy,2)
 local first,last_hit=math.max(ax,ay,0),math.min(bx,by)
 -- The native fairy animation takes about 30 frames before raising the shield.
 -- Start ahead of a measured collision; never suppress native damage writes.
 if first<31 or first>36 or first>last_hit then return end
 local player=active_player();local pair=inputs[player+1]
 pending={stock=mem:read_u16(0x203e46),deadline=frame+6,shield_deadline=frame+45,player=player,inputs=pair}
 stats.auto=stats.auto+1;pair.bomb:set_value(0);pair.shot:set_value(1)
end
tap('r',0x20291c,0x202923,'Cotton harmful incoming player envelope',function(at,d)
 if not incoming[pc.value] then return end
 if opt.auto and (pc.value==0x2149e or pc.value==0x21ee4 or pc.value==0x21f9c) then approaching() end
 if not opt.small then return end
 local x,y=centre();local value=(at<0x202920 and x or y)+((at==0x20291c or at==0x202920) and -2 or 2)
 return math.floor(value)&0xffff
end)
if opt.small then
 tap('r',0x2038d0,0x2038d1,'Cotton native terrain samples at the player core',function()
  if pc.value~=0x1e426 then return end
  local sp=cpu.state.SP.value;local caller=mem:read_u32(sp)
  if caller<0x28000 or caller>=0x28f32 then return end
  local x=cpu.state.D0.value;local y=cpu.state.D1.value
  -- Native terrain queries use the tilemap origin established at 27FC8/27FCC.
  local cx=(mem:read_u16(0x202906)>>6)-0x38+mem:read_i16(0xbf3e0)+mem:read_i16(0xbf3e4)/2
  local cy=math.floor(mem:read_i16(0x202908)/64)+0x20+mem:read_i16(0xbf3e6)+mem:read_i16(0xbf3ea)/2
  local sy=y&0xffff;if sy>=0x8000 then sy=sy-0x10000 end
  local px=math.floor(math.max(cx-2,math.min(cx+2,x&0xffff)))
  local py=math.floor(math.max(cy-2,math.min(cy+2,sy)))
  ground={sp=sp,x=x,y=y,cx=cx,cy=cy,px=px,py=py}
  cpu.state.D0.value=(x&0xffff0000)|(px&0xffff);cpu.state.D1.value=(y&0xffff0000)|(py&0xffff)
 end)
 tap('r',0x400000,0x403fff,'Restore terrain caller coordinates after native tile lookup',function(at)
  if ground and pc.value==0x1e496 and cpu.state.SP.value==ground.sp then
   cpu.state.D0.value=ground.x;cpu.state.D1.value=ground.y;stats.ground=stats.ground+1;ground=nil
  end
 end)
end
local video=manager.machine.devices[':sprites'];local flip=video and video.items['0/m_flip'] and emu.item(video.items['0/m_flip'])
local state={options=opt,taps=taps,stats=stats,points=points};_G.stg_cotton=state
emu.register_frame_done(function()
 frame=frame+1;busy=true
 local q=pending
 if q then
  if q.player~=active_player() then q.inputs.shot:clear_value();q.inputs.bomb:clear_value();pending=nil;q=nil
  elseif not q.accepted and mem:read_u16(0x203e46)<q.stock then q.accepted=true;stats.accepted=stats.accepted+1;q.inputs.shot:clear_value();q.inputs.bomb:clear_value() end
  if q and q.accepted then
   if mem:read_u8(0x202804)~=0 then q.shield=true end
   if q.shield and mem:read_u8(0x202804)==0 then pending=nil
   elseif not q.shield and frame>=q.shield_deadline then stats.failed=stats.failed+1;pending=nil;retry=frame+30 end
  elseif q and frame>=q.deadline then
   pending=nil;retry=frame+30;q.inputs.shot:clear_value();q.inputs.bomb:clear_value();stats.failed=stats.failed+1
  end
 end
 local cx,cy=centre();local old=player_motion;local player=active_player()
 if old and old.player~=player then old=nil;motion={} end
 player_motion={x=cx,y=cy,player=player,vx=old and cx-old.x or 0,vy=old and cy-old.y or 0}
 state.pending=pending;points[1]=nil;points[2]=nil
 if mem:read_u8(0x2028fc)==0 and mem:read_u8(0x20299c)==0 then
  local x,y=centre();x=x-184
  if flip and flip:read(0)~=0 then x=320-x;y=223-y end
  local player=active_player()
  if x>=0 and y>=0 and x<screen.width and y<screen.height then points[player+1]={x=x,y=y};if opt.dot then draw(screen,x,y,player) end end
 end
 busy=false
end)

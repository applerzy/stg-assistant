-- Viewpoint: isolate original receiver bounds, preserve Neo Geo projections and native B.
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local m=manager.machine
local cpu=m.devices[':maincpu'];local mem=cpu.spaces.program
local pc=cpu.state.CURPC or cpu.state.PC
local screen=m.screens[':screen'];local draw=dofile(dir..'/hitpoint_style.lua')
local player={ [0x108d3c]=1,[0x109090]=2 }
local rep={taps={},points={},raw={},small={0,0},attempt={0,0},used={0,0},opt=opt}
_G.stg_viewpoin=rep
local function s16(n)n=n&0xffff;return n>=32768 and n-65536 or n end
local function i16(a)return mem:read_i16(a) end
local f=0
local chistory={}
local pending={};local awaiting={}
local rpcs={ [0xbd02]=0x3a,[0xbd26]=0x38,[0xbd50]=0x3a,[0xbd72]=0x38,
             [0xbd08]=0x18,[0xbd56]=0x18,[0xbd30]=0x16,[0xbd78]=0x16 }
local function positive_coord(p,off)
 local v=i16(p+off)
 if opt.small then
  -- Collision coordinates on the slanted playfield project as ((X-Y)/2, -X-Y).
  -- Align the reduced core with the airframe centre, above the stock ground anchor.
  if off==0x16 or off==0x18 then return v+0x30 end
 end
 return v
end
local function warning(p,i,yradius)
 local src=cpu.state.A0.value
 if src<0x109cfe or src>=0x10ed00 or mem:read_u8(src+2)~=0x37 or mem:read_u8(p+0x52)==0
    or mem:read_u8(p+0x4c)~=0 or mem:read_u16(p+0x288)~=0 or mem:read_u8(0x1093e4)~=0
    or pending[i] or awaiting[i] then return end
 local dx=s16(cpu.state.D0.value)-positive_coord(p,0x16)
 local dy=s16(cpu.state.D1.value)-positive_coord(p,0x18)
 local key=(src<<1)|(i-1)
 local last=chistory[key];chistory[key]={f,dx,dy}
 if not last or f-last[1]<1 or f-last[1]>2 then return end
 local dt=f-last[1];local vx,vy=(dx-last[2])/dt,(dy-last[3])/dt
 if math.abs(vx)>0x180 or math.abs(vy)>0x180 then return end
 local r=cpu.state.D7.value
 local xlim=(r>>16&0xffff)+(opt.small and 0x10 or mem:read_u16(p+0x38))
 local ylim=(r&0xffff)+(opt.small and 0x10 or yradius)
 if math.abs(dx)<xlim and math.abs(dy)<ylim then return end
 for ahead=1,14 do
  if math.abs(dx+vx*ahead)<xlim and math.abs(dy+vy*ahead)<ylim then
   pending[i]={f=f,stock=mem:read_u8(p+0x52),hazard=src,horizon=ahead}
   return
  end
 end
end
for p,i in pairs(player) do
 if opt.small or opt.auto then
  rep.taps[#rep.taps+1]=mem:install_read_tap(p+0x16,p+0x3b,'Viewpoint original hostile-object collision',function(a,d,k)
   local n=pc.value;local off=rpcs[n]
   if cpu.state.A1.value~=p or not off or a~=p+off or k~=0xffff then return end
   if opt.auto and n==0xbd02 then warning(p,i,d) end
   if not opt.small or (n==0xbd50 or n==0xbd56 or n==0xbd72 or n==0xbd78) and cpu.state.D3.value&2~=0 then return end
   rep.small[i]=rep.small[i]+1
   if off==0x38 or off==0x3a then return math.min(d,0x10) end
   return (d+0x30)&0xffff
  end)
 end
 if opt.auto then
  rep.taps[#rep.taps+1]=mem:install_read_tap(p+0x42,p+0x43,'Viewpoint native B button edge',function(_,d,k)
   if pc.value~=0x9db4 or cpu.state.A0.value~=p or k~=0x00ff then return end
   local q=pending[i]
   if not q then return end
   pending[i]=nil
   if f>q.f+2 or mem:read_u8(p+0x52)~=q.stock or mem:read_u8(0x1093e4)~=0 then return end
   awaiting[i]=q
   rep.attempt[i]=rep.attempt[i]+1
   return d|0x20
  end)
 end
end
-- The renderer traverses the game's depth-ordered object chain. Promote only
-- native hostile pellets that would be hidden by a visible player's airframe.
local chain=0x1081d8
local saved
local function signed_projection(a)
 return i16(a+6)/16,(0xc40-i16(a+8))/16-16
end
if opt.layer~=false then
 rep.layer=0
 rep.taps[#rep.taps+1]=mem:install_read_tap(chain,chain+3,'Viewpoint stable enemy bullet order',function(a,d,k)
  if pc.value~=0x54b8 or k~=0xffff then return end
  if a==chain then
   local nodes,body,seen={},{},{}
   local tail=(d<<16)|mem:read_u16(chain+2)
   while tail~=0 do
    if tail<0x108000 or tail>=0x10ee00 or tail&1~=0 or #nodes>=380 or seen[tail] then return end
    seen[tail]=true
    nodes[#nodes+1]=tail
    if player[tail] and (mem:read_u8(tail)&0x40)==0 then
     local x,y=signed_projection(tail)
     body[#body+1]={#nodes,x,y}
    end
    tail=mem:read_u32(tail+0xe)
   end
   if #body==0 then return end
   local normal,front={},{}
   for n,p in ipairs(nodes) do
    local promote=false
    if mem:read_u8(p+2)==0x37 and (mem:read_u8(p)&0x40)==0 then
     local x,y=signed_projection(p)
     for _,q in ipairs(body) do
      if n<q[1] and math.abs(x-q[2])<32 and math.abs(y-q[3])<32 then promote=true;break end
     end
    end
    local out=promote and front or normal
    out[#out+1]=p
   end
   if #front==0 then return end
   for _,p in ipairs(front) do normal[#normal+1]=p end
   saved={head=normal[1]}
   for i,p in ipairs(normal) do
    local a=p+0xe;local old=mem:read_u32(a);local next=normal[i+1] or 0
    if old~=next then
     saved[#saved+1]={a,old}
     mem:write_u32(a,next)
    end
   end
   rep.layer=rep.layer+#front
  end
  if saved then return a==chain and (saved.head>>16) or (saved.head&0xffff) end
 end)
 rep.taps[#rep.taps+1]=mem:install_read_tap(0x10763e,0x10763f,'Viewpoint restore gameplay depth chain',function()
  if pc.value~=0x5514 or not saved then return end
  for _,link in ipairs(saved) do mem:write_u32(link[1],link[2]) end
  saved=nil
 end)
end
local projected={}
for p,i in pairs(player) do
 rep.taps[#rep.taps+1]=mem:install_read_tap(p+8,p+9,'Viewpoint airframe projection',function()
  if pc.value~=0x5628 or cpu.state.A0.value~=p or mem:read_u16(p+0x3c)~=12 then return end
  local rawx=i16(p+6)/16-(320-screen.width)//2
  local rawy=(0xc40-i16(p+8))/16-16
  if opt.small then rawy=rawy-6 end
  if rawx>=0 and rawx<screen.width and rawy>=0 and rawy<screen.height then projected[i]={rawx,rawy,cpu.state.D7.value&0xffff} end
 end)
end
local latest={}
emu.register_frame_done(function()
 f=f+1
 for p,i in pairs(player) do
  local q=awaiting[i]
  if q then
   awaiting[i]=nil
   if mem:read_u8(p+0x52)==q.stock-1 then rep.used[i]=rep.used[i]+1 end
  end
  rep.raw[i]=projected[i];rep.points[i]=latest[i]
  if opt.dot and latest[i] then draw(screen,latest[i][1],latest[i][2],i-1) end
  latest[i]=projected[i]
  projected[i]=nil
 end
end,'frame')


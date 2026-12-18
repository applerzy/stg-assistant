-- Blazing Star, original Neo Geo cartridge.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(f:read('*a'));f:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem=cpu.spaces.program
local pc,sp=cpu.state.CURPC or cpu.state.PC,cpu.state.SP or cpu.state.A7
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local players={[0x103800]=1,[0x104400]=2}
local taps,points={},{}
local stats={small=0,layer=0,auto=0}
_G.stg_blazstar={taps=taps,points=points,stats=stats}

if opt.small then
 local bounds={
  [0x4f98a]='A1',[0x4f996]='A1',
  [0x4fc46]='A6',[0x4fc64]='A6',[0x4fc94]='A6',[0x4fcb4]='A6',
 }
 for actor in pairs(players) do
  taps[#taps+1]=mem:install_read_tap(actor+0x28,actor+0x2b,'Blazing Star received-hit radius',function(_,v,mask)
   local address=pc.value
   local reg=bounds[address]
   if not reg or cpu.state[reg].value~=actor or mask~=0xffff then return end
   -- The direct calls to the same overlap routine handle item collection.
   if reg=='A6' and mem:read_u32(sp.value)~=0x4fae8 then return end
   stats.small=stats.small+1
   return math.min(1,v)
  end)
 end
end

if opt.auto then
 local breaks={
  [0x8f3e]={0x103800,0x0020,48},[0x8f48]={0x104400,0x2000,48},
  [0xd000]={0x103800,0x0020},[0xd00a]={0x104400,0x2000},
 }
 taps[#taps+1]=mem:install_read_tap(0x1014b6,0x1014bb,'Blazing Star charged Break input',function(_,value,mask)
  local attack=breaks[pc.value]
  if not attack then return end
  local player,button,radius=table.unpack(attack)
  if (mask&button)==0 or (value&button)~=0 or mem:read_u8(player+2)~=20
    or mem:read_u8(player+4)&3~=0 or mem:read_u16(0x109c2e)>=8 then return end
  local shot=cpu.state.A0.value
  local px=mem:read_i16(player+0xc)+mem:read_i16(player+0x26)
  local py=mem:read_i16(player+8)+mem:read_i16(player+0x24)
  local hx,hy=mem:read_u16(player+0x2a),mem:read_u16(player+0x28)
  if opt.small then hx,hy=math.min(1,hx),math.min(1,hy) end
  local sx,sy
  if radius then
   sx,sy=mem:read_i16(player+0xc)-8,mem:read_i16(player+8)
  else
   radius=(mem:read_u16(shot+0x30)+1)*32
   sx,sy=mem:read_i16(shot+0xc),mem:read_i16(shot+8)
  end
  -- Reserve an existing charged attack for shots that can reach the core
  -- and pass through the actual shield or blast first.
  for actor=0x105000,0x106b40,0x40 do
   if mem:read_u16(actor)==0x43 and mem:read_u8(actor+2)==8 then
    local x=mem:read_i32(actor+0xc)/65536+mem:read_i16(actor+0x26)
    local y=mem:read_i32(actor+8)/65536+mem:read_i16(actor+0x24)
    local vx,vy=mem:read_i32(actor+0x14)/65536,mem:read_i32(actor+0x10)/65536
    local bx,by=mem:read_u16(actor+0x2a),mem:read_u16(actor+0x28)
    local dx,dy=math.abs(x-px),math.abs(y-py)
    if (dx>=hx+bx or dy>=hy+by) and dx<=hx+bx+6*math.abs(vx) and dy<=hy+by+6*math.abs(vy) then
     for frame=1,6 do
      if math.abs(x+vx*frame-px)<hx+bx and math.abs(y+vy*frame-py)<hy+by
          and math.abs(x+vx-sx)<radius+bx and math.abs(y+vy-sy)<radius+by then
       stats.auto=stats.auto+1
       return value|button
      end
     end
    end
   end
  end
 end)
end

if not opt.dot and opt.layer==false then return end

-- The game prepares two alternating arrays of hardware sprite columns.
-- Each native renderer call appends the complete columns for one actor.
local banks={{},{}};local marks={}
local function bank_build() return (mem:read_u16(0x10989a)&1)+1 end
local function buffers(bank)
 local offset=(bank-1)*0x1680
 return 0x106b80+offset,0x107d80+offset,0x107fc0+offset
end
local function origin(value,range)
 value=value&511
 return value>=range and value-512 or value
end
local function rectangle(entry,y_base,x_base)
 local y_word=mem:read_u16(y_base+2*entry.first)
 local y=origin(512-(y_word>>7),384)
 local x=origin(mem:read_u16(x_base+2*entry.first)>>7,448)
 return x,y,16*entry.length,16*(y_word&0x3f)
end
local function overlaps(a,b,y_base,x_base)
 local x,y,w,h=rectangle(a,y_base,x_base)
 local u,v,l,k=rectangle(b,y_base,x_base)
 return x<u+l and u<x+w and y<v+k and v<y+h
end

taps[#taps+1]=mem:install_write_tap(0x109898,0x109899,'Blazing Star begin native sprite list',function()
 if pc.value==0x3fe0 then banks[bank_build()]={} end
end)
taps[#taps+1]=mem:install_write_tap(0x109888,0x10988b,'Blazing Star rendered object ownership',function(address)
 local instruction=pc.value
 if address~=0x109888 or (instruction~=0x42f6 and instruction~=0x438a) then return end
 local bank=bank_build()
 local graphics=buffers(bank)
 local first=(mem:read_u32(address)-graphics)//16
 local last=(cpu.state.A2.value-graphics)//16
 if last<=first or first<0 or last>288 then return end
 local actor=cpu.state.A0.value
 local kind=mem:read_u16(actor)
 local id=kind==0x10 and players[actor]
 local bullet=kind==0x43 and mem:read_u8(actor+2)==8
 local entry={first=first,length=last-first,id=id,bullet=bullet}
 if id then
  entry.x=(mem:read_i16(actor+0xc)+mem:read_i16(actor+0x26))&511
  entry.y=(mem:read_i16(actor+8)+mem:read_i16(actor+0x24))&511
 end
 banks[bank][#banks[bank]+1]=entry
end)

taps[#taps+1]=mem:install_read_tap(0x109adc,0x109adf,'Blazing Star upload player and projectile sprites',function(_,count,mask)
 if pc.value~=0x43f0 or mask~=0xffff then return end
 local bank=3-bank_build()
 local entries=banks[bank]
 local graphics,ys,xs=buffers(bank)
 local bodies={}
 marks={}
 for _,entry in ipairs(entries) do
  if entry.id then
   bodies[#bodies+1]=entry
   local x=entry.x-(320-screen.width)//2
   local y=entry.y-16
   if x>=0 and x<screen.width and y>=0 and y<screen.height then marks[entry.id]={x=x,y=y} end
  end
 end
 if opt.layer==false or #bodies==0 or entries.uploaded then return end
 local stable,front={},{}
 for _,entry in ipairs(entries) do
  local promote=false
  if entry.bullet then
   for _,body in ipairs(bodies) do
    if entry.first<body.first and overlaps(entry,body,ys,xs) then promote=true;break end
   end
  end
  local group=promote and front or stable
  group[#group+1]=entry
 end
 if #front==0 then return end
 local columns={}
 for _,group in ipairs({stable,front}) do
  for _,entry in ipairs(group) do
   for col=entry.first,entry.first+entry.length-1 do columns[#columns+1]=col end
  end
 end
 -- Only reorder a full uploaded prefix, including all columns of each chain.
 if #columns~=count then return end
 local original={}
 for col=0,count-1 do
  local record={mem:read_u16(ys+2*col),mem:read_u16(xs+2*col)}
  for n=0,3 do record[3+n]=mem:read_u32(graphics+16*col+4*n) end
  original[col]=record
 end
 for i,col in ipairs(columns) do
  local dst=i-1
  if dst~=col then
   local record=original[col]
   mem:write_u16(ys+2*dst,record[1]);mem:write_u16(xs+2*dst,record[2])
   for n=0,3 do mem:write_u32(graphics+16*dst+4*n,record[3+n]) end
  end
 end
 -- Upload is native and uses this bank only once before it is rebuilt.
 entries.uploaded=true
 stats.layer=stats.layer+#front
end)

emu.register_frame_done(function()
 for i=1,2 do
  points[i]=marks[i]
  if points[i] and opt.dot then draw(screen,points[i].x,points[i].y,i-1) end
 end
end)



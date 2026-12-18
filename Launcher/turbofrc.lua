-- Turbo Force parent set. Coordinates and sprite ownership follow the arcade CPU.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local pc=cpu.state.CURPC or cpu.state.PC
local sp=cpu.state.SP or cpu.state.A7
local mem=cpu.spaces.program
local screen=machine.screens[':screen']
local flip=emu.item(machine.devices[':'].items['0/m_flip_screen'])
local draw=dofile(folder..'/hitpoint_style.lua')
local pilots={0xc1f6e,0xc1fd6,0xc203e}
local ids={[pilots[1]]=1,[pilots[2]]=2,[pilots[3]]=3}
local taps,points,visible,shots={},{},{},{}
local stats={small=0,layer=0}
_G.stg_turbofrc={taps=taps,points=points,visible=visible,stats=stats}

local extent={
 [0x6460]={0x22,0xc,2},[0x646a]={0x1e,0xe,2},
 [0x6474]={0x20,0xc,-3},[0x647e]={0x1c,0xe,-3},
 [0x649c]={0x22,0xc,2},[0x64a6]={0x1e,0xe,2},
 [0x64b0]={0x20,0xc,-3},[0x64ba]={0x1c,0xe,-3},
}
local function core(pilot)
 return mem:read_u16(pilot+0xe)+16,mem:read_u16(pilot+0xc)+16
end
if opt.small or opt.layer~=false then
 for _,pilot in ipairs(pilots) do
  taps[#taps+1]=mem:install_read_tap(pilot+0x1c,pilot+0x23,'Turbo Force received contact',function(a,_,mask)
   local address=pc.value
   local bounds=extent[address]
   if not bounds or a~=pilot+bounds[1] or mask~=0xffff or cpu.state.A5.value~=pilot then return end
   -- The single-rectangle helper also collects items. Only the hostile call uses $636a.
   if address>=0x649c and mem:read_u32(sp.value&0xfffff)~=0x636a then return end
   if opt.layer~=false then
    local actor=cpu.state.A6.value&0xfffff
    local index=actor-0xfb2d0
    if index>=0 and index<26*0x62 and index%0x62==0 then shots[actor]=mem:read_u32(actor) end
   end
   if opt.small then
    stats.small=stats.small+1
    local x,y=core(pilot)
    return ((bounds[2]==0xc and y or x)+bounds[3])&0xffff
   end
  end)
 end
end

local buffered,commands={},{}
local video_base=0xfc400
local frame=0
local changing=false
if opt.dot or opt.layer~=false then
 taps[#taps+1]=mem:install_write_tap(0xc10e0,0xc15df,'Turbo Force staging sprite ownership',function(a,_,mask)
  if a%8~=6 or mask~=0xffff then return end
  buffered[a-6]=nil
  local address=pc.value
  if address~=0x2d44 and address~=0x2e76 then return end
  local actor=cpu.state.A6.value&0xfffff
  local id=ids[actor]
  if id and mem:read_u32((sp.value+4)&0xfffff)==0x44a6 then
   local x,y=core(actor)
   if not opt.small then
    x=(mem:read_u16(actor+0x1c)+mem:read_u16(actor+0x1e))//2
    y=(mem:read_u16(actor+0x20)+mem:read_u16(actor+0x22))//2
   end
   buffered[a-6]={frame=frame,id=id,x=x-0x300+mem:read_u16(0xc1e46),y=y-0x300}
  elseif opt.layer~=false and shots[actor] and shots[actor]==mem:read_u32(actor) then
   buffered[a-6]={frame=frame,shot=true}
  end
 end)
 taps[#taps+1]=mem:install_write_tap(video_base,video_base+0x3f7,'Turbo Force native sprite copy',function(a,_,mask)
  if changing or a%8~=6 or mask~=0xffff then return end
  local owner=pc.value==0x2df8 and buffered[(cpu.state.A0.value-8)&0xfffff]
  commands[a-6]=owner and owner.frame>=frame-1 and owner or nil
 end)
end

local function wrap(value)
 return ((value+16)&511)-16
end
local function rectangle(row,flipped)
 local x,y=row[2]&511,row[1]&511
 local tx,ty=32-(row[2]>>12),32-(row[1]>>12)
 local nx,ny=((row[3]>>8)&7)+1,((row[3]>>12)&7)+1
 if flipped then x=308-x-tx*(nx-1)//2;y=208-y-ty*(ny-1)//2 end
 return wrap(x),wrap(y),(tx*nx+1)//2,(ty*ny+1)//2
end
local function overlaps(a,b)
 return a.x<b.x+b.w and b.x<a.x+a.w and a.y<b.y+b.h and b.y<a.y+a.h
end

local undo,marks={},{}
emu.register_frame_done(function()
 frame=frame+1
 changing=true
 for at,v in pairs(undo) do mem:write_u16(at,v) end
 changing=false
 undo={}
 for id=1,3 do
  points[id]=marks[id]
  local p=points[id]
  if p and opt.dot then draw(screen,p.x,p.y,id-1) end
  visible[id]=nil
 end
 marks={}
 if not opt.dot and opt.layer==false then return end
 coroutine.wrap(function()
  local delay=screen:time_until_pos(240)-0.0000001
  if delay<=0 or not emu.wait(delay) then return end
  local first=video_base+8*(mem:read_u16(video_base+0x3fc)&127)
  local flipped=flip:read(0)~=0
  local entries,body={},{}
  for at=video_base+0x3f0,first,-8 do
   local row={mem:read_u16(at),mem:read_u16(at+2),mem:read_u16(at+4),mem:read_u16(at+6)}
   local own=commands[at]
   if row[3]&0x80~=0 then
    row.own,row.at=own,at
    row.x,row.y,row.w,row.h=rectangle(row,flipped)
    entries[#entries+1]=row
    if own and own.id then
     body[#body+1]=row
     local x,y=wrap(own.x),wrap(own.y)
     if flipped then x,y=wrap(323-own.x),wrap(223-own.y) end
     if x>=0 and x<352 and y>=0 and y<240 then
      marks[own.id]={x=x,y=y}
      visible[own.id]=row
     end
    end
   end
  end
  if opt.layer==false or #body==0 then return end
  local front,rest={},{}
  for _,row in ipairs(entries) do
   local promote=false
   if row.own and row.own.shot then
    for _,v in ipairs(body) do
     if (row.at<v.at or (row[3]&0x10)<(v[3]&0x10)) and overlaps(row,v) then promote=true;break end
    end
   end
   local group=promote and front or rest
   group[#group+1]=row
  end
  if #front==0 then return end
  changing=true
  local count=0
  for _,group in ipairs({front,rest}) do
   for _,row in ipairs(group) do
    count=count+1
    local dest=entries[count]
    for n=1,4 do
     local v=row[n]
     if group==front and n==3 then v=v|0x10 end
     if dest[n]~=v then
      local addr=dest.at+2*(n-1)
      undo[addr]=dest[n]
      mem:write_u16(addr,v)
     end
    end
   end
  end
  changing=false
  stats.layer=stats.layer+#front
 end)()
end)


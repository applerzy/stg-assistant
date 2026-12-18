-- Daioh (set 1), native received contacts and X1-001 sprite commands.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem=cpu.spaces.program
local pc=cpu.state.CURPC or cpu.state.PC
local screen=machine.screens[':screen']
local device=machine.devices[':spritegen']
local code=emu.item(device.items['0/m_spritecode'])
local ypos=emu.item(device.items['0/m_spriteylow'])
local ctrl=emu.item(device.items['0/m_spritectrl'])
local draw=dofile(folder..'/hitpoint_style.lua')
local planes={0x105cc4,0x105d04}
local ids={[planes[1]]=1,[planes[2]]=2}
local taps,points,slots,pending={},{},{},{}
local stats={small=0,layer=0,spent={0,0}}
_G.stg_daioh={taps=taps,points=points,slots=slots,stats=stats}
local frame=0
local fuselage_y_offset=-5
local function center(p)
 return mem:read_i16(p+2),mem:read_i16(p+4)+fuselage_y_offset
end

local compare={
 [0xa71a]={0x38,2,1},[0xa720]={0x3c,4,1},
 [0xa726]={0x3a,2,-1},[0xa72c]={0x3e,4,-1},
}
local bomb_button={
 [0xf836]={0,0x20},[0xf894]={1,0x20},[0xf868]={2,0x20},
 [0xf984]={0,1},[0xf9b0]={1,2},[0xf99a]={2,4},
}
local debit={[0x1005e]=true,[0x10070]=true,[0x11d96]=true,[0x11da8]=true,[0x25154]=true,[0x25166]=true}
for id,body in ipairs(planes) do
 local stock=0x107550+(id-1)*2
 if opt.small then
  taps[#taps+1]=mem:install_read_tap(body+0x38,body+0x3f,'Daioh received fuselage core',function(a,v,mask)
   local op=compare[pc.value]
   if not op or mask~=0xffff or a~=body+op[1] or cpu.state.A1.value~=body or mem:read_u8(body)~=0x10 then return end
   stats.small=stats.small+1
   local inset=op[2]==4 and fuselage_y_offset or 0
   return (mem:read_i16(body+op[2])+inset+op[3])&0xffff
  end)
 end
 if opt.auto then
  taps[#taps+1]=mem:install_write_tap(body+0x14,body+0x15,'Daioh lethal received contact',function(_,v,mask)
   if pc.value~=0xa77a or mask~=0xffff or v~=0 or cpu.state.A1.value~=body or mem:read_u8(body)~=0x10 then return end
   if pending[id] then return 1 end
   if mem:read_u16(stock)==0 or mem:read_u16(0x10756c)~=0 then return end
   pending[id]=frame
   return 1
  end)
  taps[#taps+1]=mem:install_read_tap(body+0x22,body+0x33,'Daioh native bomb button',function(a,v,mask)
   local q,op=pending[id],bomb_button[pc.value]
   if q and op and mask==0xff and cpu.state.A4.value==body
      and (op[2]==0x20 or op[1]==mem:read_u16(body+0x24)) then
    return v&~op[2]
   end
  end)
  taps[#taps+1]=mem:install_write_tap(stock,stock+1,'Daioh native bomb inventory debit',function()
   if pending[id] and debit[pc.value] then
    pending[id]=nil
    stats.spent[id]=stats.spent[id]+1
   end
  end)
 end
end

local function signature(c,x,y)
 return string.pack('<I2I2I1',c,x,y&255)
end
local owners,prior={},{}
if opt.dot or opt.layer~=false then
 taps[#taps+1]=mem:install_write_tap(0xb00000,0xb03fff,'Daioh sprite provenance',function(_,v,mask)
  if pc.value~=0x93e0 or mask~=0xffff then return end
  local owner=cpu.state.A0.value
  local kind=mem:read_u8(owner)
  local id=ids[owner]
  -- Native hostile-shot allocation uses actor slots $08 through $2f.
  local shot=owner>=0x103084 and owner<=0x103a44 and kind>=0x20 and kind<0x40 and mem:read_u16(owner+0x14)>0
  if not shot and (not id or kind~=0x10) then return end
  local x=mem:read_u16(cpu.state.A1.value-2)
  local y=mem:read_u16(cpu.state.A2.value-2)
  local key=signature(v,x,y)
  if shot then owners[key]={shot=true} return end
  local px,py=center(owner)
  owners[key]={id=id,px=px,py=py}
 end)
end

local function raster(x,y,flipped)
 x=x&511
 if flipped then y=264-y end
 y=(256-((y+(flipped and -18 or 14))&255)-8)&255
 if y>=240 then y=y-256 end
 return x,y
end

local undo={}
local marks={}
emu.register_frame_done(function()
 frame=frame+1
 for _,row in ipairs(undo) do
  code:write(row[1],row[3]);code:write(row[1]+0x200,row[4]);ypos:write(row[2],row[5])
 end
 undo={}
 for id,p in pairs(marks) do draw(screen,p.x,p.y,id-1) end
 for id=1,2 do
  points[id]=marks[id]
  local q=pending[id]
  if q and frame-q>=3 then
   if mem:read_u8(planes[id])==0x10 then mem:write_u16(planes[id]+0x14,0) end
   pending[id]=nil
  end
 end
 marks={}
 if not opt.dot and opt.layer==false then return end
 coroutine.wrap(function()
  local delay=screen:time_until_pos(248)-0.0000001
  if delay<=0 or not emu.wait(delay) then return end
  local c=ctrl:read(1)
  local bank=((c~((~c)<<1))&0x40)~=0 and 0x1000 or 0
  local flipped=ctrl:read(0)&0x40~=0
  local entries,bodies={},{}
  for id=1,2 do slots[id]={} end
  for i=0,0x1ff do
   local tile,x,y=code:read(bank+i),code:read(bank+0x200+i),ypos:read(i)
   local key=signature(tile,x,y)
   local own=owners[key] or prior[key]
   local sx,sy=raster(x,y,flipped)
   local entry={index=i,tile=tile,x=x,y=y,sx=sx,sy=sy,own=own}
   entries[i]=entry
   if own and own.id and sx<384 and sy>-16 and sy<240 then
    bodies[#bodies+1]=entry
    local id=own.id
    slots[id][#slots[id]+1]=i
    if opt.dot then
     local cx=flipped and 382-own.py or own.py
     local cy=flipped and (8+own.px)&255 or (240-own.px)&255
     if cx>=0 and cx<384 and cy<240 then marks[id]={x=cx,y=cy} end
    end
   end
  end
  prior,owners=owners,{}
  if opt.layer==false or #bodies==0 then return end
  local front,rest={},{}
  local function overlaps(entry)
   if not entry.own or not entry.own.shot then return false end
   for _,body in ipairs(bodies) do
    if entry.index>body.index and math.abs(body.sx-entry.sx)<16 and math.abs(body.sy-entry.sy)<16 then return true end
   end
   return false
  end
  for i=0,0x1ff do
   local entry=entries[i]
   local dest=overlaps(entry) and front or rest
   dest[#dest+1]=entry
  end
  if #front==0 then return end
  local i=0
  for _,list in ipairs({front,rest}) do
   for _,entry in ipairs(list) do
    local old=entries[i]
    if old.tile~=entry.tile or old.x~=entry.x or old.y~=entry.y then
     undo[#undo+1]={bank+i,i,old.tile,old.x,old.y}
     code:write(bank+i,entry.tile);code:write(bank+0x200+i,entry.x);ypos:write(i,entry.y)
    end
    i=i+1
   end
  end
  stats.layer=stats.layer+#front
 end)()
end)

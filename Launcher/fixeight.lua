-- FixEight original set, three native players with a shared bomb inventory.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local pc=cpu.state.CURPC or cpu.state.PC
local mem=cpu.spaces.program
local screen=machine.screens[':screen']
local vdp_tag=machine.devices[':gp9001'] and ':gp9001' or ':gp9001_0'
local vdp=machine.devices[vdp_tag]
local sprites=emu.item(machine.devices[vdp_tag..':spriteram'].items['0/m_buffered'])
local scrollx=emu.item(vdp.items['0/m_sp.scrollx'])
local scrolly=emu.item(vdp.items['0/m_sp.scrolly'])
local draw=dofile(folder..'/hitpoint_style.lua')
local project=dofile(folder..'/gp9001_core_position.lua')
local flip=emu.item(vdp.items['0/m_sp.flip'])
local pilots={0x102690,0x102710,0x102790}
local ids={[pilots[1]]=1,[pilots[2]]=2,[pilots[3]]=3}
local bomb_slots={0x103a10,0x103ad0,0x103b90}
local stock=0x100676
local taps,points,pending={},{},{}
local stats={spent={0,0,0},small=0,layer=0}
_G.stg_fixeight={taps=taps,points=points,stats=stats}
local frame=0
local core_offset=-8*128
local native_boxes={[0x12a5c]=true,[0x12476]=true}
local function core(body)
 return mem:read_u16(body+6)+core_offset,mem:read_u16(body+8)
end
if opt.small then
 for _,body in ipairs(pilots) do
  taps[#taps+1]=mem:install_read_tap(body+6,body+9,'FixEight received core position',function(a,v,mask)
   local q=pc.value
   if mask~=0xffff or not native_boxes[q] then return end
   if q==0x12476 and cpu.state.A1.value==body then
    if a==body+6 then return (v+core_offset+0x200)&0xffff end
   elseif q==0x12a5c and a==body+6 and cpu.state.A4.value==body then
    return (v+core_offset)&0xffff
   end
  end)
 end
 local extent={[0x12480]=true,[0x12a70]=true,[0x12a82]=true,[0x12aa0]=true,[0x12ab0]=true}
 taps[#taps+1]=mem:install_read_tap(0x11f0c,0x11f1b,'FixEight received contact extents',function(_,_,mask)
  local q=pc.value
  if mask~=0xffff or not extent[q] then return end
  local body=q==0x12480 and cpu.state.A1.value or cpu.state.A4.value
  if not ids[body] then return end
  stats.small=stats.small+1
  return 3*128
 end)
end
if opt.auto then
 for id,body in ipairs(pilots) do
  taps[#taps+1]=mem:install_read_tap(body,body+1,'FixEight received lethal contact',function(_,v,mask)
   if pc.value~=0xe5f2 or cpu.state.A6.value~=body or mask&0xff00==0 or v&0x4000==0 or mem:read_u8(body+1)&0x40~=0 then return end
   if pending[id] then return v&0xbfff end
   if mem:read_u16(stock)==0 or mem:read_u16(bomb_slots[id]+0x60)~=0
      or mem:read_u8(body+0x31)&0x84~=0 or mem:read_u16(body+0x48)~=0
      or mem:read_u16(0x100670+2*(id-1))==0 then return end
   pending[id]=frame
   return v&0xbfff
  end)
  taps[#taps+1]=mem:install_read_tap(body+0x30,body+0x31,'FixEight native bomb button',function(_,v,mask)
   if pending[id] and pc.value==0xe036 and mask&0xff00~=0 and cpu.state.A6.value==body then
    return v|0x2000
   end
  end)
 end
 taps[#taps+1]=mem:install_write_tap(stock,stock+1,'FixEight native bomb inventory debit',function()
  if pc.value~=0xe084 then return end
  local id=ids[cpu.state.A6.value]
  if id and pending[id] then pending[id]=nil;stats.spent[id]=stats.spent[id]+1 end
 end)
end
local voffs=emu.item(vdp.items['0/m_voffs'])
local owners,marks={},{}
if opt.dot or opt.layer~=false then
 taps[#taps+1]=mem:install_write_tap(0x300004,0x300005,'FixEight native sprite ownership',function(_,v)
  local q=pc.value
  if q~=0xe8e and q~=0xdb4 and q~=0xe0e and q~=0xece then return end
  local i=voffs:read(0)
  if i<0x1800 or i>=0x1c00 or i%4~=0 then return end
  local slot=i-0x1800
  owners[slot]=nil
  if v&0x8000==0 then return end
  local actor=cpu.state.A6.value
  local id=ids[actor]
  if id and q==0xe8e and (i==mem:read_u16(actor+0xe) or i==mem:read_u16(actor+0xe)+4) then
   local x,y=core(actor)
   owners[slot]={id=id,main=i==mem:read_u16(actor+0xe),x=x>>7,y=y>>7,attr=v}
  elseif opt.layer~=false and actor>=0x1022d0 and actor<0x102690 and (actor-0x1022d0)%0x30==0 and mem:read_u8(0x101712)&0x80==0 then
   owners[slot]={shot=true,attr=v}
  end
 end)
end
local undo={}
emu.register_frame_done(function()
 frame=frame+1
 for slot,v in pairs(undo) do sprites:write(slot,v) end
 undo={}
 for id=1,3 do
  points[id]=marks[id]
  local p=points[id]
  if p and opt.dot then draw(screen,p.x,p.y,id-1) end
  if pending[id] and frame-pending[id]>=2 then
   pending[id]=nil
   local body=pilots[id]
   if mem:read_u16(body)&0x8000~=0 then mem:write_u8(body,mem:read_u8(body)|0x40) end
  end
 end
 marks={}
 if not opt.dot and opt.layer==false then return end
 coroutine.wrap(function()
  local delay=screen:time_until_pos(240)-0.0000001
  if delay<=0 or not emu.wait(delay) then return end
  local sx,sy,fl=scrollx:read(0),scrolly:read(0),flip:read(0)
  local dx,dy=8-sx,8-sy
  local bodies={}
  local function sprite_box(slot,a)
   local w=((sprites:read(slot+2)&15)+1)*8
   local h=((sprites:read(slot+3)&15)+1)*8
   local x,y=project(sprites,slot,sx,sy,fl,w//2,h//2)
   return {x=x,y=y,w=w,h=h,priority=a&0xf00}
  end
  for slot,owner in pairs(owners) do
   local a=sprites:read(slot)
   if owner.id and a&0xf0ff==owner.attr&0xf0ff and a&0x8000~=0 then
    if opt.layer~=false then bodies[#bodies+1]=sprite_box(slot,a) end
    local x,y=owner.x+dx,owner.y+dy
    if owner.main and x>=0 and x<320 and y>=0 and y<240 then marks[owner.id]={x=x,y=y} end
   end
  end
  if opt.layer==false or #bodies==0 then return end
  for slot,owner in pairs(owners) do
   local a=sprites:read(slot)
   if owner.shot and a&0xf0ff==owner.attr&0xf0ff then
    local shot=sprite_box(slot,a)
    local priority=shot.priority
    for _,body in ipairs(bodies) do
     if shot.priority<body.priority and math.abs(shot.x-body.x)*2<shot.w+body.w and math.abs(shot.y-body.y)*2<shot.h+body.h then
      priority=math.max(priority,math.min(body.priority+0x100,0xf00))
     end
    end
    if priority>shot.priority then
     undo[slot]=a
     sprites:write(slot,(a&0xf0ff)|priority)
     stats.layer=stats.layer+1
    end
   end
  end
 end)()
end)


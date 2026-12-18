-- Grind Stormer, the bomb-equipped arcade revision.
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
local flip=emu.item(vdp.items['0/m_sp.flip'])
local draw=dofile(folder..'/hitpoint_style.lua')
local project_core=dofile(folder..'/gp9001_core_position.lua')
local player,stock=0x1005e8,0x10065e
local ship_slot=0x1ab4-0x1800 -- 0x1ab0 is the shadow
local shot_first,shot_last=0x1abc-0x1800,0x1b60-0x1800
local contacts={[0x1f52e]=true,[0x1f5e8]=true,[0x1f610]=true}
local geometry={[0x1f4ec]=true,[0x1f4f0]=true,[0x1f4fa]=true,[0x1f4fe]=true}
local frame,pending=0,nil
local taps={}
local stats={small=0,attempts=0,consumed=0,layer=0}
local report={taps=taps,stats=stats}
_G.stg_grindstm=report

local function playing() return mem:read_u16(0x1005de)==0 end
if opt.small then
 taps[#taps+1]=mem:install_read_tap(player+0x10,player+0x17,'Grind Stormer received hitbox',function(_,v,mask)
  if mask==0xffff and geometry[pc.value] and playing() then
   stats.small=stats.small+1
   return math.min(v,0x100)
  end
 end)
end
if opt.auto then
 taps[#taps+1]=mem:install_write_tap(player,player+1,'Grind Stormer incoming hit',function(_,v,mask)
  if mask&0xff00==0 or v&0x9300~=0x9000 or not contacts[pc.value] or not playing() then return end
  if pending then return v&0xefff end
  if mem:read_u16(stock)==0 or mem:read_u32(0x10062a)~=0 or mem:read_u8(player+0x2d)~=0 then return end
  pending=frame
  stats.attempts=stats.attempts+1
  return v&0xefff
 end)
 taps[#taps+1]=mem:install_read_tap(0x100690,0x100691,'Grind Stormer native B request',function(_,v,mask)
  if pending and mask&0xff~=0 and pc.value==0x2704 then return v|0x20 end
 end)
 taps[#taps+1]=mem:install_write_tap(stock,stock+1,'Grind Stormer native bomb debit',function()
  if pending and pc.value==0x271e then
   pending=nil
   stats.consumed=stats.consumed+1
  end
 end)
end

local function position()
 local attr=sprites:read(ship_slot)
 if attr&0x8000==0 or mem:read_u16(player)&0x9000~=0x8000 or mem:read_u8(player+0x2d)>=0x40 then return end
 -- This center already equals the native collision anchor.
 local x,y=project_core(sprites,ship_slot,scrollx:read(0),scrolly:read(0),flip:read(0),16,16)
 if x>=0 and x<320 and y>=0 and y<240 then return {x=x,y=y} end
end

local point
emu.register_frame_done(function()
 frame=frame+1
 if pending and frame-pending>=2 then
  pending=nil
  local state=mem:read_u16(player)
  if playing() and state&0x9000==0x8000 then mem:write_u16(player,state|0x1000) end
 end
 report.point=point
 if point then draw(screen,point.x,point.y,0) end
 point=nil
 if playing() and (opt.dot or opt.layer~=false) then
  coroutine.wrap(function()
   local delay=screen:time_until_pos(240)-0.0000001
   if delay<=0 or not emu.wait(delay) then return end
   if opt.dot then point=position() end
   if opt.layer~=false then
    local ship=sprites:read(ship_slot)
    local priority=ship&0xf00
    if ship&0x8000==0 then return end
    for slot=shot_first,shot_last,4 do
     local attr=sprites:read(slot)
     if attr&0x8000~=0 and attr&0xf00<priority then
      sprites:write(slot,(attr&0xf0ff)|priority)
      stats.layer=stats.layer+1
     end
    end
   end
  end)()
 end
end)

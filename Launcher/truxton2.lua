-- Truxton II / Tatsujin Oh, simultaneous two-player arcade set.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local pc=cpu.state.CURPC or cpu.state.PC
local mem=cpu.spaces.program
local screen=machine.screens[':screen']
local tag=machine.devices[':gp9001'] and ':gp9001' or ':gp9001_0'
local vdp=machine.devices[tag]
local sprites=emu.item(machine.devices[tag..':spriteram'].items['0/m_buffered'])
local scrollx=emu.item(vdp.items['0/m_sp.scrollx'])
local scrolly=emu.item(vdp.items['0/m_sp.scrolly'])
local flip=emu.item(vdp.items['0/m_sp.flip'])
local draw=dofile(folder..'/hitpoint_style.lua')
local project_core=dofile(folder..'/gp9001_core_position.lua')
local planes={0x1005e2,0x100622}
local stocks={0x10042c,0x10044a}
local buttons={0x100430,0x10044e}
local bombs={0x100de2,0x1016e2}
local pending,taps={},{}
local frame=0
local stats={small=0,attempts=0,consumed=0,layer=0}
local report={taps=taps,stats=stats}
_G.stg_truxton2=report
local hull_geometry={[0x258f0]=true,[0x258f6]=true,[0x258fe]=true,[0x25904]=true}
local target_geometry={[0x2591a]=true,[0x25924]=true,[0x25934]=true,[0x2593e]=true}
local core_x,core_y=16,16
local hits={[0x2588c]=true,[0x258c0]=true}
local function playing() return mem:read_u8(0x1002a3)&0x80==0 end
local function body_receiving(plane,source_geometry)
 if source_geometry then
  return cpu.state.A0.value==plane and cpu.state.A2.value==0x28
 end
 local enemy=cpu.state.A0.value
 return cpu.state.A1.value==plane and enemy>=0x1018e2 and enemy<=0x1020a2
end
for id,plane in ipairs(planes) do
 if opt.small then
  taps[#taps+1]=mem:install_read_tap(plane+8,plane+0xb,'Truxton II received core position',function(address,v,mask)
   if mask~=0xffff or not playing() then return end
   local instruction=pc.value
   if instruction==0x258e4 and body_receiving(plane,true)
      or (instruction==0x25910 or instruction==0x2592e) and body_receiving(plane,false) then
    local x_axis=address==plane+8
    local sprite_offset=mem:read_u16(plane+(x_axis and 0xc or 0xe))&0xff80
    local offset=(x_axis and core_x or core_y)*0x80-sprite_offset
    local flip_bit=x_axis and 0x10 or 0x20
    if mem:read_u8(plane+4)&flip_bit~=0 then offset=-offset end
    return math.max(0,math.min(v+offset,0xffff))
   end
  end)
  taps[#taps+1]=mem:install_read_tap(plane+0x12,plane+0x19,'Truxton II received core extents',function(_,v,mask)
   if mask~=0xffff or not playing() then return end
   if hull_geometry[pc.value] and body_receiving(plane,true)
      or target_geometry[pc.value] and body_receiving(plane,false) then
    stats.small=stats.small+1
    return 0x100
   end
  end)
 end
 if opt.auto then
  taps[#taps+1]=mem:install_write_tap(plane,plane+1,'Truxton II received collision',function(_,v,mask)
   if mask&0xff00==0 or v&0xd200~=0xd000 or not hits[pc.value] or not playing() then return end
   if pending[id] then return v&0xbfff end
   if mem:read_u16(stocks[id])==0 or mem:read_u8(bombs[id])&0x80~=0 then return end
   pending[id]=frame
   stats.attempts=stats.attempts+1
   return v&0xbfff
  end)
  taps[#taps+1]=mem:install_read_tap(buttons[id],buttons[id]+1,'Truxton II native B button',function(_,v,mask)
   if pending[id] and mask&0xff~=0 and pc.value==0x2eb8 then return v|0x20 end
  end)
  taps[#taps+1]=mem:install_read_tap((id==1 and 0x10004e or 0x10005e),(id==1 and 0x10004f or 0x10005f),'Truxton II B rising edge',function(_,v)
   if pending[id] and pc.value==0x2eb4 then return 0 end
  end)
  taps[#taps+1]=mem:install_write_tap(stocks[id],stocks[id]+1,'Truxton II native bomb debit',function()
   if pending[id] and pc.value==0x2ee0 then
    pending[id]=nil
    stats.consumed=stats.consumed+1
   end
  end)
 end
end
local function sample(plane)
 if mem:read_u16(plane)&0xd200~=0x9000 then return end
 local slot=mem:read_u16(plane+0x10)-0x1800
 if slot<0 or slot+3>=sprites.count or sprites:read(slot)&0x8000==0 then return end
 local x,y=project_core(sprites,slot,scrollx:read(0),scrolly:read(0),flip:read(0),core_x,core_y)
 if x>=0 and x<320 and y>=0 and y<240 then return {x=x,y=y} end
end
local points={}
emu.register_frame_done(function()
 frame=frame+1
 for id,requested in pairs(pending) do
  if frame-requested>=2 then
   pending[id]=nil
   local flags=mem:read_u16(planes[id])
   if playing() and flags&0xd200==0x9000 then mem:write_u16(planes[id],flags|0x4000) end
  end
 end
 report.points=points
 for id,point in pairs(points) do draw(screen,point.x,point.y,id-1) end
 points={}
 if playing() and (opt.dot or opt.layer~=false) then
  coroutine.wrap(function()
   local delay=screen:time_until_pos(240)-0.0000001
   if delay<=0 or not emu.wait(delay) then return end
   local priority=0
   for id,plane in ipairs(planes) do
    if opt.dot then points[id]=sample(plane) end
    local slot=mem:read_u16(plane+0x10)-0x1800
    if slot>=0 and slot+3<sprites.count and sprites:read(slot)&0x8000~=0 then priority=math.max(priority,sprites:read(slot)&0xf00) end
   end
   if opt.layer~=false then
    -- 24 native enemy projectile slots, including their native animations.
    for slot=0x1d8,0x234,4 do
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

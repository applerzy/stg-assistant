-- Dogyuun, original arcade parent set.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'))
file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local pc=cpu.state.CURPC or cpu.state.PC
local mem=cpu.spaces.program
local screen=machine.screens[':screen']
local vdp=machine.devices[':gp9001_0']
local sprites=emu.item(machine.devices[':gp9001_0:spriteram'].items['0/m_buffered'])
local scrollx=emu.item(vdp.items['0/m_sp.scrollx'])
local scrolly=emu.item(vdp.items['0/m_sp.scrolly'])
local flip=emu.item(vdp.items['0/m_sp.flip'])
local draw=dofile(folder..'/hitpoint_style.lua')
local project_core=dofile(folder..'/gp9001_core_position.lua')
local planes={0x102a5a,0x102b1a}
local lives={0x1003e8,0x1003ea}
local slots={0x370,0x3ec}
local buttons={0x100448,0x10044a}
local pilot_state={0x100011,0x100019}
local taps,points,pending,protected_until={},{},{},{}
local stats={consumed={0,0},layer=0}
local frame=0
_G.stg_dogyuun={taps=taps,points=points,stats=stats}

local function half_size(word) return ((word&0xf)+1)*4 end
local function shift_core(plane,x_axis)
 local word=mem:read_u16(plane+(x_axis and 0x2a or 0x2c))
 local offset=(word&0xff80)+half_size(word)*0x80
 local flag=x_axis and 0x1000 or 0x2000
 if mem:read_u16(plane+0x22)&flag~=0 then offset=-offset-0x80 end
 return offset
end

for id,plane in ipairs(planes) do
 if opt.small then
  -- $46b0 checks bounding rectangles. Here A6 owns the struck hull.
  local extents={[0x46c2]=true,[0x46d4]=true,[0x46ee]=true,[0x46fe]=true}
  taps[#taps+1]=mem:install_read_tap(plane+4,plane+0xb,'Dogyuun received core extents',function(_,_,mask)
   if mask==0xffff and cpu.state.A6.value==plane and extents[pc.value] then return 0x81 end
  end)
  taps[#taps+1]=mem:install_read_tap(plane+0x26,plane+0x29,'Dogyuun received core position',function(a,v,mask)
   if mask~=0xffff or cpu.state.A6.value~=plane then return end
   if a==plane+0x26 and pc.value==0x46b6 then return (v+shift_core(plane,true))&0xffff end
   if a==plane+0x28 and pc.value==0x46e2 then return (v+shift_core(plane,false))&0xffff end
  end)
 end
 if opt.auto then
  local hits={[0x4498]=true,[0x45e4]=true,[0x464a]=true}
  taps[#taps+1]=mem:install_write_tap(plane+2,plane+3,'Dogyuun received lethal contact',function(_,v,mask)
   if mask&0xff00==0 or v&0x8000==0 or not hits[pc.value] then return end
   if pending[id] or frame<(protected_until[id] or 0) then return v&0x7fff end
   local flags=mem:read_u16(plane)
   local module_owner=flags&0x0800~=0 and 3-id or id
   local equipped=planes[module_owner]
   if flags&0x8480~=0x8000 or mem:read_u16(equipped+0x12)~=0xc or mem:read_u16(equipped+0x14)~=0xc
      or mem:read_u8(pilot_state[id])&2==0 or mem:read_u8(plane+0xf)&0x10~=0
      or mem:read_u8(0x10019f)&0x40~=0 or mem:read_u16(0x10149a)&0x8000~=0 then return end
   pending[id]={frame=frame,owner=module_owner}
   return v&0x7fff
  end)
  taps[#taps+1]=mem:install_read_tap(buttons[id],buttons[id]+1,'Dogyuun native bomb button',function(_,v)
   if pending[id] and pc.value==0x6e7e then return v|0x20 end
  end)
  taps[#taps+1]=mem:install_write_tap(plane+0x14,plane+0x15,'Dogyuun native bomb module consumed',function(_,v,mask)
   if pc.value~=0x6f84 or mask~=0xffff or v~=0 then return end
   for controller,request in pairs(pending) do
    if request.owner==id then
     stats.consumed[id]=stats.consumed[id]+1
     pending[controller]=nil
     protected_until[controller]=frame+30
     break
    end
   end
  end)
 end
end

emu.register_frame_done(function()
 frame=frame+1
 for id,requested in pairs(pending) do
  if frame-requested.frame>=2 then
   pending[id]=nil
   local plane=planes[id]
   if mem:read_u16(plane)&0x8080==0x8000 and mem:read_u16(lives[id])>0 then
    mem:write_u16(plane+2,mem:read_u16(plane+2)|0x8000)
   end
  end
 end
 if opt.dot then for id,p in pairs(points) do draw(screen,p.x,p.y,id-1) end end
 if not opt.dot and opt.layer==false then return end
 coroutine.wrap(function()
  local delay=screen:time_until_pos(240)-0.0000001
  if delay<=0 or not emu.wait(delay) then return end
  local priority
  for id,slot in ipairs(slots) do
   local attr=sprites:read(slot)
   points[id]=nil
   if attr&0x8000~=0 and mem:read_u16(planes[id])&0x8480==0x8000 and mem:read_u16(lives[id])>0 then
    priority=math.max(priority or 0,attr&0xf00)
    if opt.dot then
     local x,y=project_core(sprites,slot,scrollx:read(0),scrolly:read(0),flip:read(0),
             half_size(sprites:read(slot+2)),half_size(sprites:read(slot+3)))
     if x>=0 and x<320 and y>=0 and y<240 then points[id]={x=x,y=y} end
    end
   end
  end
  if opt.layer~=false and priority then
   -- The exclusive enemy-shot pool $10255a uses GP9001 sprite slots $1ab0..$1afc.
   local foreground=math.min(priority+0x100,0xf00)
   for slot=0x2b0,0x2fc,4 do
    local attr=sprites:read(slot)
    if attr&0x8000~=0 and attr&0xf00<foreground then
     sprites:write(slot,(attr&0xf0ff)|foreground)
     stats.layer=stats.layer+1
    end
   end
  end
 end)()
end)

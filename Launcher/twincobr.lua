-- Twin Cobra (World). The DSP exchanges its working player record with the host.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local config=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(config:read('*a'));config:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem=cpu.spaces.program
local pc=cpu.state.CURPC or cpu.state.PC
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local order=dofile(folder..'/toaplan_sprite_order.lua')
local video=machine.devices[':spriteram16'] or machine.devices[':spriteram']
local buffer=emu.item(assert(video.items['0/m_buffered']))
local planes={0x30020,0x30080}
local pending,protection={},{}
local frame,taps,stats=0,{}, {small=0,attempts=0,consumed=0,layer=0}
local report={taps=taps,stats=stats}
_G.stg_twincobr=report
local function identity(plane) return (mem:read_u8(plane+0x1b)&1)+1 end
local function dsp_collision()
 local p=pc.value
 return p==0x23c30 or p==0x23c54
end
local geometry={[0x222ee]=true,[0x222f2]=true,[0x222fe]=true,[0x22302]=true,
 [0x22314]=true,[0x22318]=true,[0x22322]=true,[0x22326]=true}
for _,plane in ipairs(planes) do
 if opt.small then
  taps[#taps+1]=mem:install_read_tap(plane+8,plane+15,'Twin Cobra received collision geometry',function(_,data,mask)
   if mask==0xffff and (dsp_collision() or geometry[pc.value]) then
    stats.small=stats.small+1
    return math.min(data,0x100)
   end
  end)
 end
 if opt.auto then
  taps[#taps+1]=mem:install_write_tap(plane+0x18,plane+0x19,'Twin Cobra received collision',function(_,data,mask)
   local p=pc.value
   if mask&0xff00==0 or data&0xe000~=0xc000
       or not (dsp_collision() or p==0x21fbc or p==0x21fea or p==0x2228e or p==0x222bc) then return end
   local id=identity(plane)
   if pending[id] or (protection[id] or 0)>frame then return data&0xbfff end
   if mem:read_u16(plane+0x2c)==0 or mem:read_u16(0x30998)|mem:read_u16(0x309b8)~=0 then return end
   pending[id]=frame
   mem:write_u8(plane+0x2f,mem:read_u8(plane+0x2f)|8)
   stats.attempts=stats.attempts+1
   return data&0xbfff
  end)
  taps[#taps+1]=mem:install_write_tap(plane+0x2c,plane+0x2d,'Twin Cobra native bomb debit',function()
   if pc.value~=0x26d28 then return end
   local id=identity(plane)
   if pending[id] then
    pending[id]=nil
    protection[id]=frame+34
    stats.consumed=stats.consumed+1
   end
  end)
 end
end
local function live(slot)
 return buffer:read(slot+1)&0xc00~=0 and buffer:read(slot+3)>>7~=0x100
end
local function sample(plane)
 local raw=mem:read_u16(plane+0x1e)
 local slot=raw//2
 if raw%8~=0 or slot+15>=buffer.count or mem:read_u16(plane+0x18)&0x6000~=0 then return end
 local left,right,top,bottom=512,-512,512,-512
 for i=slot,slot+12,4 do
  if not live(i) then return end
  local attr=buffer:read(i+1)
  local x=(buffer:read(i+2)>>7)-31-(attr&0x100~=0 and 15 or 0)
  local y=(buffer:read(i+3)>>7)-16
  left,right,top,bottom=math.min(left,x),math.max(right,x),math.min(top,y),math.max(bottom,y)
 end
 if right-left~=16 or bottom-top~=16 then return end
 local x,y=(left+right)//2+8,(top+bottom)//2+8
 if x>=0 and x<screen.width and y>=0 and y<screen.height then return {x=x,y=y} end
end
local function projectile_order()
 local enemy={}
 for object=0x309c0,0x30ca0,0x20 do
  local slot=mem:read_u16(object+0x1e)//2
  if mem:read_u16(object+0x18)==0x8000 and slot>0 and slot%4==0 and slot+3<buffer.count
     and live(slot) and buffer:read(slot)==mem:read_u16(object) then enemy[slot]=true end
 end
 if order(buffer,live,enemy) then stats.layer=stats.layer+1 end
end
local points={}
emu.register_frame_done(function()
 frame=frame+1
 for _,plane in ipairs(planes) do
  local id=identity(plane)
  if pending[id] and frame-pending[id]>=2 and mem:read_u16(plane+0x18)&0xe000==0x8000 then
   pending[id]=nil
   mem:write_u8(plane+0x2f,mem:read_u8(plane+0x2f)&0xf7)
   mem:write_u16(plane+0x18,mem:read_u16(plane+0x18)|0x4000)
  end
 end
 report.points=points
 for id,point in pairs(points) do draw(screen,point.x,point.y,id-1) end
 points={}
 if opt.dot or opt.layer~=false then
  coroutine.wrap(function()
   local delay=screen:time_until_pos(240)-0.0000001
   if delay<=0 or not emu.wait(delay) then return end
   if opt.dot and mem:read_u16(0x31834)&4~=0 then
    for _,plane in ipairs(planes) do
     if mem:read_u16(plane+0x2c)>0 or mem:read_u16(plane+0x18)~=0 then
      points[identity(plane)]=sample(plane)
     end
    end
   end
   if opt.layer~=false then projectile_order() end
  end)()
 end
end)

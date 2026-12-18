-- Batsugun, original three-airframe arcade set.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'))
file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local pc=cpu.state.CURPC or cpu.state.PC
local mem=cpu.spaces.program
local screen=machine.screens[':screen']
local vdp=machine.devices[':gp9001_1']
local sprites=emu.item(machine.devices[':gp9001_1:spriteram'].items['0/m_buffered'])
local scrollx=emu.item(vdp.items['0/m_sp.scrollx'])
local scrolly=emu.item(vdp.items['0/m_sp.scrolly'])
local flip=emu.item(vdp.items['0/m_sp.flip'])
local draw=dofile(folder..'/hitpoint_style.lua')
local project_core=dofile(folder..'/gp9001_core_position.lua')
local planes={0x1013f2,0x101432}
local lives={0x10139a,0x10139c}
local bombs={0x103cf6,0x103ef6}
local slots={0x254,0x25c}
local taps,points,requests={},{},{}
local stats={attempts={0,0},consumed={0,0}}
local frame=0
_G.stg_batsugun={taps=taps,points=points,stats=stats}

local core_x,core_y=16,16
if opt.small then
 local padding=0x3c800
 local function call(address) return {0x4eb9,address>>16,address&0xffff} end
 local function patch(address,before,after)
  assert(#before==#after)
  for i,word in ipairs(before) do
   assert(mem:read_u16(address+(i-1)*2)==word,'Unexpected Batsugun geometry routine')
  end
  for i,word in ipairs(after) do mem:write_direct_u16(address+(i-1)*2,word) end
 end
 local function store(address,words)
  local zeros={}
  for i=1,#words do zeros[i]=0 end
  patch(address,zeros,words)
 end
 -- Native coordinates are in 1/128-pixel units. Keep pickup bounds native
 -- between the projectile and enemy-body loops.
 local small={0x302d,0x0006,0x0640,0x1080+(core_x-16)*0x80,0x3200,0x0441,0x0100,
              0x342d,0x0008,0x0642,0x1080+(core_y-16)*0x80,0x3602,0x0443,0x0100,0x4e75}
 local native={}
 for address=0x3a5ce,0x3a5f9,2 do native[#native+1]=mem:read_u16(address) end
 native[#native+1]=0x4df9
 native[#native+1]=0x0010
 native[#native+1]=0x3976
 native[#native+1]=0x4e75
 local ram=call(padding)
 ram[#ram+1]=0x4df9
 ram[#ram+1]=0x0010
 ram[#ram+1]=0x2136
 ram[#ram+1]=0x4e75
 store(padding,small)
 store(padding+0x40,native)
 store(padding+0x80,ram)
 patch(0x3a5ce,{0x302d,0x0006,0x3200},call(padding))
 patch(0x3a5d4,{0xd06d,0x0010},{0x6000,0x0024})
 patch(0x3a65a,{0x4df9,0x0010,0x3976},call(padding+0x40))
 patch(0x3a6fa,{0x4df9,0x0010,0x2136},call(padding+0x80))
end

if opt.auto then
 local hits={[0x3a64c]=true,[0x3a740]=true,[0x3a75a]=true,[0x3a7b2]=true,[0x3a7cc]=true}
 for id,plane in ipairs(planes) do
  local stock=plane+0x22
  local input=0x101c72+(id-1)*2
  taps[#taps+1]=mem:install_write_tap(plane,plane+1,'Batsugun native incoming hit',function(_,v,mask)
   if mask&0xff00==0 or v&0x9600~=0x9000 or not hits[pc.value] or mem:read_u16(lives[id])==0 then return end
   if requests[id] then return v&0xefff end
   if mem:read_u8(plane+0x2c)~=0 or mem:read_u16(stock)==0 or mem:read_u16(bombs[id])~=0 or mem:read_u16(0x10529a)~=0 then return end
   requests[id]=frame
   stats.attempts[id]=stats.attempts[id]+1
   return v&0xefff
  end)
  taps[#taps+1]=mem:install_read_tap(input,input+1,'Batsugun native bomb request',function(_,v,mask)
   if requests[id] and mask&0xff~=0 and pc.value==0x205a then return v|0x20 end
  end)
  taps[#taps+1]=mem:install_write_tap(stock,stock+1,'Batsugun native bomb debit',function()
   if requests[id] and pc.value==0x2098 then
    requests[id]=nil
    stats.consumed[id]=stats.consumed[id]+1
   end
  end)
 end
end

emu.register_frame_done(function()
 frame=frame+1
 for id,request in pairs(requests) do
  if frame-request>=2 then
   requests[id]=nil
   local flags=mem:read_u16(planes[id])
   if flags&0x9600==0x8000 and mem:read_u16(lives[id])~=0 then mem:write_u16(planes[id],flags|0x1000) end
  end
 end
 if opt.dot then for id,p in pairs(points) do draw(screen,p.x,p.y,id-1) end end
 if not opt.dot then return end
 coroutine.wrap(function()
  local delay=screen:time_until_pos(240)-0.0000001
  if delay<=0 or not emu.wait(delay) then return end
  for id,slot in ipairs(slots) do
   local attr=sprites:read(slot)
   points[id]=nil
   if attr&0x8000~=0 and mem:read_u16(lives[id])~=0 and mem:read_u16(planes[id])&0x8400==0x8000 then
    local x,y=project_core(sprites,slot,scrollx:read(0),scrolly:read(0),flip:read(0),core_x,core_y)
    if x>=0 and x<320 and y>=0 and y<240 then points[id]={x=x,y=y} end
   end
  end

 end)()
end)

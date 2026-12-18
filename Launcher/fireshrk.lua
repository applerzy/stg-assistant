-- Fire Shark (export). The native player update swaps the two object records.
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
local fcu=machine.devices[':fcu'] or machine.devices[':']
local buffer=emu.item(assert(fcu.items['0/m_buffered_spriteram']))
local sizes=emu.item(assert(fcu.items['0/m_buffered_spritesizeram']))
local flip=emu.item(assert(fcu.items['0/m_flipscreen'] or fcu.items['0/m_fcu_flipscreen']))
local planes={0xc16c2,0xc1722}
local bomb=0xc1622
local pending,protection={},{}
local frame,taps,stats=0,{}, {small=0,attempts=0,consumed=0,layer=0}
local report={taps=taps,stats=stats}
_G.stg_fireshrk=report
local function identity(plane) return (mem:read_u16(plane+0x54)&1)+1 end
local extents={
 [0x2536]=true,[0x253a]=true,[0x2544]=true,[0x2548]=true,
 [0x255a]=true,[0x255e]=true,[0x2566]=true,[0x256a]=true,
 [0x257c]=true,[0x2584]=true,[0x2594]=true,[0x259a]=true,
}
local hit_pc={[0x2364]=true,[0x2520]=true}
local function can_bomb(plane)
 local limit=mem:read_u16(0xc1eac)
 return mem:read_u16(plane+0x26)>0 and mem:read_u16(bomb+0x18)==0
    and (limit==0 and mem:read_u16(0xc1e12)>=0x28
      or limit>0 and (limit<0x76 or limit==0x76 and mem:read_u16(0xc1e12)<0x28))
end
for _,plane in ipairs(planes) do
 if opt.small then
  taps[#taps+1]=mem:install_read_tap(plane+8,plane+15,'Fire Shark received collision geometry',function(_,data,mask)
   if mask==0xffff and extents[pc.value] then
    stats.small=stats.small+1
    return math.min(data,0x100)
   end
  end)
 end
 if opt.auto then
  taps[#taps+1]=mem:install_write_tap(plane+0x18,plane+0x19,'Fire Shark received collision',function(_,data,mask)
   if mask&0xff00==0 or data&0xe000~=0xc000 or not hit_pc[pc.value] then return end
   local id=identity(plane)
   if pending[id] or (protection[id] or 0)>frame then return data&0xbfff end
   if not can_bomb(plane) then return end
   pending[id]=frame
   mem:write_u8(plane+0x1b,mem:read_u8(plane+0x1b)|8)
   stats.attempts=stats.attempts+1
   return data&0xbfff
  end)
 end
end
if opt.auto then
 taps[#taps+1]=mem:install_write_tap(planes[1]+0x26,planes[1]+0x27,'Fire Shark native bomb debit',function()
  if pc.value~=0x84e8 then return end
  local id=identity(planes[1])
  if pending[id] then
   pending[id]=nil
   protection[id]=frame+15
   stats.consumed=stats.consumed+1
  end
 end)
end

local function live(slot)
 return buffer:read(slot)&0x8000==0 and buffer:read(slot+1)~=0
end
local function sample(plane)
 local slot=mem:read_u16(plane+0x1e)
 if slot%4~=0 or slot+3>=buffer.count or not live(slot)
     or mem:read_u16(plane+0x18)&0x6000~=0 then return end
 local attr=buffer:read(slot+1)
 local size=sizes:read((attr>>6)&63)
 if attr>>12~=0xb or (size&15)<2 or ((size>>4)&15)<2 then return end
 local x,y=buffer:read(slot+2)>>7,buffer:read(slot+3)>>7
 if x>=384 then x=x-512 end
 if y>=384 then y=y-512 end
 x=x+(size&15)*4;y=y+((size>>4)&15)*4
 local flipped=flip:read(0)
 if flipped==true or flipped==1 then x=screen.width-x;y=screen.height-y end
 if x>=0 and x<screen.width and y>=0 and y<screen.height then return {x=x,y=y} end
end
local function projectile_order()
 local enemy={}
 for object=0xc1782,0xc1962,0x20 do
  local slot=mem:read_u16(object+0x1e)
  if mem:read_u16(object+0x18)==0x8000 and slot%4==0 and slot+3<buffer.count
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
   mem:write_u8(plane+0x1b,mem:read_u8(plane+0x1b)&0xf7)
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
   if opt.dot then
    for _,plane in ipairs(planes) do
     if mem:read_u16(plane+0x26)>0 or mem:read_u16(plane+0x18)~=0 then
      points[identity(plane)]=sample(plane)
     end
    end
   end
   if opt.layer~=false then projectile_order() end
  end)()
 end
end)


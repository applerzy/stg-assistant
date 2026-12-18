-- Alcon, US arcade set of Slap Fight.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem=cpu.spaces.program
local pc=cpu.state.CURPC or cpu.state.PC
local screen=machine.screens[':screen']
local sprites=emu.item(machine.devices[':spriteram'].items['0/m_buffered'])
local flip=emu.item(machine.devices[':'].items['0/m_flip_screen_x'])
local draw=dofile(folder..'/hitpoint_style.lua')
local body,stars,status=0xc1bf,0xc18f,0xc1c5
local taps={}
local stats={small=0,layer=0,attempts=0,consumed=0}
local report={taps=taps,stats=stats}
_G.stg_alcon=report
local frame,pending=0,nil
-- The main sprite's center lies three X and four Y collision units from
-- the logical object anchor. The Z80 collision routine works in 2px units.
local core_x,core_y=3,4
local collision_center={[0x6918]=core_x,[0x6998]=core_x,[0x692b]=core_y,[0x69ab]=core_y}
local extents={
 [0x691c]=true,[0x6924]=true,[0x692f]=true,[0x6937]=true,
 [0x699c]=true,[0x69a4]=true,[0x69af]=true,[0x69b7]=true,
}
local function playing() return mem:read_u8(0xc17f)==4 and mem:read_u8(0xc002)&1~=0 end
if opt.small then
 taps[#taps+1]=mem:install_read_tap(body+2,body+5,'Alcon received collision center',function(_,v)
  local offset=collision_center[pc.value]
  if offset and cpu.state.IX.value==body and playing() then return math.min(v+offset,255) end
 end)
 taps[#taps+1]=mem:install_read_tap(body+11,body+14,'Alcon received collision box',function(_,v)
  if extents[pc.value] and cpu.state.IX.value==body and playing() then
   stats.small=stats.small+1
   return 1
  end
 end)
end
if opt.auto then
 taps[#taps+1]=mem:install_write_tap(status,status,'Alcon incoming hit',function(_,v)
  if pc.value~=0x6964 or v&0xc1~=0xc0 or not playing() then return end
  if pending then return v&0xbf end
  local count=mem:read_u8(stars)
  if count==0 or count&7~=0 or mem:read_u8(body)~=0 or mem:read_u8(0xc190)&0x80~=0
     or mem:read_u8(0xc003)<0x30 or mem:read_u8(0xc1a8)&0x80~=0 then return end
  pending=frame
  stats.attempts=stats.attempts+1
  return v&0xbf
 end)
 taps[#taps+1]=mem:install_read_tap(0xc1a6,0xc1a6,'Alcon native shield button',function(_,v)
  if pending and pc.value==0x2375 then return v|0x10 end
 end)
 taps[#taps+1]=mem:install_write_tap(stars,stars,'Alcon native star debit',function(_,v)
  if pending and v==0 and pc.value==0x25ee and mem:read_u8(body)~=0 then
   pending=nil
   stats.consumed=stats.consumed+1
  end
 end)
end

local function point()
 -- The normal body is a 2-by-2 group. Its first tile is 8px ahead
 -- of the logical X anchor and 8px behind the logical Y anchor.
 local slot=mem:read_u8(0xc1ce)*4
 local x=sprites:read(slot+1)|((sprites:read(slot+2)&1)<<8)
 local y=sprites:read(slot+3)
 if x==0x180 then return end
 -- The Z80 compares [anchor-1, anchor+1) at 2px granularity.
 -- Draw midway between the two accepted coordinates in each axis.
 x=x-13-8+core_x*2-1
 y=(y-17+8+core_y*2-1)&255
 local flipped=flip:read(0)
 if flipped==true or type(flipped)=="number" and flipped~=0 then x=299-x;y=(221-y)&255 end
 if x>=0 and x<screen.width and y>=0 and y<screen.height then return {x=x,y=y} end
end

local saved={}
local function projectiles()
 local first=mem:read_u8(0xc148)
 local rest,shots={},{}
 for slot=0,sprites.count//4-1 do
  local tile=sprites:read(slot*4)
  local group=slot>=first and slot<first+32 and tile>=0xf8 and tile<=0xfb and shots or rest
  group[#group+1]=slot
 end
 if #shots==0 then return end
 local index,moved=0,{}
 for _,group in ipairs({rest,shots}) do
  for _,slot in ipairs(group) do
   if slot~=index then
    for lane=0,3 do
     local at=index*4+lane
     local value=sprites:read(slot*4+lane)
     if value~=sprites:read(at) then moved[at]=value end
    end
   end
   index=index+1
  end
 end
 for at,value in pairs(moved) do saved[at]=sprites:read(at);sprites:write(at,value) end
 stats.layer=stats.layer+1
end

local previous
emu.register_frame_done(function()
 frame=frame+1
 if pending and frame-pending>=2 then
  pending=nil
  local flags=mem:read_u8(status)
  if playing() and flags&0xc1==0x80 then mem:write_u8(status,flags|0x40) end
 end
 for at,value in pairs(saved) do sprites:write(at,value) end
 saved={}
 report.point=previous
 if previous then draw(screen,previous.x,previous.y,0) end
 previous=nil
 if playing() and (opt.dot or opt.layer~=false) then
  coroutine.wrap(function()
   local delay=screen:time_until_pos(240)-0.0000001
   if delay<=0 or not emu.wait(delay) then return end
   if opt.dot and mem:read_u8(status)&0xc1==0x80 then previous=point() end
   if opt.layer~=false then projectiles() end
  end)()
 end
end)

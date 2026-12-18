-- Fighting Hawk (World). The slave Z80 handles both types of incoming contact.
if _G.stg_fhawk then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(f:read('*a'))
f:close()

local machine=manager.machine
local main,slave=machine.devices[':maincpu'],machine.devices[':slave']
local mem,collision=main.spaces.program,slave.spaces.program
local screen=machine.screens[':screen']
local sprites=emu.item(assert(main.items['0/m_sprram_buffer']))
local draw=dofile(folder..'/hitpoint_style.lua')
local taps={}
local frame,guardUntil=0,0
local core,displayed,pending,restored
local function read_tap(space,first,last,name,callback)
 taps[#taps+1]=space:install_read_tap(first,last,name,callback)
end

local function code(slot)
 local a=slot*8
 return sprites:read(a)|(sprites:read(a+1)<<8)
end
local function origin(slot)
 local a=slot*8
 local x=sprites:read(a+4)|((sprites:read(a+5)&1)<<8)
 local y=sprites:read(a+6)
 return x>=319 and x-512 or x,y>=239 and y-256 or y
end
local function ship()
 local tile=code(0)
 if tile<0x18e5 or tile>0x18fe then return end
 local x,y=origin(0)
 -- The straight formation carries the fuselage in the first tile.
 -- In banking formations the fuselage crosses the first two tiles.
 if tile==0x18e5 then y=y+8
 elseif tile==0x18e9 or tile==0x18ea then y=y+15
 else y=y+16 end
 return {x=x,y=y,player=mem:read_u8(0x9000)&1}
end

if opt.small then
 -- The six-pixel projectile core occupies +5..+10 in its native slot.
 -- Keep its footprint and the enemy body extents; shrink the player to 3x3.
 local yOffsets={
  [0x05ac]=7,[0x05f2]=-24,
  [0x06ad]=2,[0x06c2]=15,
  [0x073d]=-2,[0x0754]=19,[0x07a9]=-2,[0x07c0]=3,
 }
 local xOffsets={
  [0x05cc]=16,[0x05e1]=-16,[0x0612]=9,[0x0627]=-5,
  [0x06d7]=6,[0x06fa]=3,[0x0769]=6,[0x078d]=3,
  [0x07d5]=6,[0x07f8]=3,
 }
 read_tap(collision,0xf007,0xf009,'Fighting Hawk received-hit geometry',function(a)
  if not core then return end
  local pc=slave.state.CURPC.value
  if a==0xf007 then
   local offset=yOffsets[pc]
   if offset then return (core.y+offset)&255 end
  else
   local offset=xOffsets[pc]
   if offset then return ((core.x+offset)>>(8*(a-0xf008)))&255 end
  end
 end)
end

if opt.auto then
 -- Defer the common damage flag through one evaluation of the native B input.
 read_tap(mem,0x9013,0x9013,'Fighting Hawk defer incoming damage',function(_,damage)
  if main.state.CURPC.value~=0x517e then return end
  if damage~=1 then restored=nil;return end
  if restored or mem:read_u8(0x9006)>1 then return end
  if frame<guardUntil then mem:write_u8(0x9013,0);return 0 end
  local stock=mem:read_u8(0x9012)
  if stock==0 or mem:read_u8(0x9048)~=0 or mem:read_u8(0xa388)~=0 then return end
  if not core or mem:read_u8(0xa208)~=1 then return end
  pending=stock
  mem:write_u8(0x9013,0)
  return 0
 end)
 read_tap(mem,0xa373,0xa373,'Fighting Hawk native bomb request',function(_,input)
  if pending and main.state.CURPC.value==0x570f then return input|0x20 end
 end)
 read_tap(mem,0xa388,0xa388,'Fighting Hawk resolve native bomb request',function()
  if not pending or main.state.CURPC.value~=0x5acd then return end
  if mem:read_u8(0x9012)==pending-1 then guardUntil=frame+30
  else restored=true;mem:write_u8(0x9013,1) end
  pending=nil
 end)
end

local function order_bullets()
 -- Native hostile projectiles occupy the dedicated 35..50 pool.
 -- TC0090LVC gives the earliest opaque sprite pixel priority.
 local front={}
 for slot=35,50 do
  local tile=code(slot)
  if tile==0x1bbb or tile==0x1bbc then
   local x,y=origin(slot)
   if math.abs(x+8-core.x)<=23 and math.abs(y+8-core.y)<=30 then
    front[slot]=true
   end
  end
 end
 if not next(front) then return end
 local bytes={}
 local function append(slot)
  for i=0,7 do bytes[#bytes+1]=sprites:read(slot*8+i) end
 end
 for slot=35,50 do if front[slot] then append(slot) end end
 for slot=0,50 do if not front[slot] then append(slot) end end
 for i,value in ipairs(bytes) do sprites:write(i-1,value) end
end

_G.stg_fhawk={options=opt,taps=taps,displayed=function()return displayed end}
emu.register_frame_done(function()
 frame=frame+1
 displayed=core
 coroutine.wrap(function()
  -- Line 240 renders the completed image, then latches sprite RAM for the next.
  if emu.wait(screen:time_until_pos(242)) then
   core=ship()
   if core then order_bullets() end
  end
 end)()
 if not displayed or not opt.dot or mem:read_u8(0xa208)~=1 then return end
 local x,y=displayed.x,displayed.y
 if mem:read_u8(0xfe04)&0x10~=0 then x,y=320-x,256-y end
 if x>=0 and x<320 and y>=16 and y<240 then draw(screen,x,y-16,displayed.player) end
end)

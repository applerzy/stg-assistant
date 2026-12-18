-- Rabio Lepus (Japan). The game has separate terrain, pickup and received-hit paths.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem=cpu.spaces.program
local pc,sp=cpu.state.CURPC or cpu.state.PC,cpu.state.SP or cpu.state.A7
local screen=machine.screens[':screen']
local items=machine.devices[':'].items
local draw=dofile(folder..'/hitpoint_style.lua')
local players={0xfc3d0,0xfc3f0}
local sprite_ram=0x60000
local bounds_table=0x3f5a
-- The game's collision Y axis is inverted. Its coordinates project 30 pixels
-- below the origin used for the 16-by-32 hardware sprites.
local collision_y_bias=30
local small={10,4,19,4}
local operands={[0x18bb8]=0,[0x18bbe]=1}
local points,taps={},{}
local stats={small=0,layer=0}
_G.stg_rabiolep={points=points,taps=taps,stats=stats}

if opt.small then
 taps[#taps+1]=mem:install_read_tap(bounds_table,bounds_table+0x1ff,'Rabio Lepus received-hit rectangle',function(_,v,mask)
  local field=operands[pc.value]
  local p=cpu.state.A2.value&0xfffff
  if not field or (p~=players[1] and p~=players[2]) then return end
  -- Two return addresses and the native routine's saved registers separate
  -- this read from the call that applies damage to the player.
  if mem:read_u32((sp.value+40)&0xfffff)~=0x3ad6 then return end
  -- Pickups share the received-contact search but branch past damage.
  local actor=cpu.state.A3.value&0xfffff
  if mem:read_u8(actor+7)&4~=0 then return end
  local axis=cpu.state.D7.value&2
  local replacement=small[axis+field+1]
  stats.small=stats.small+1
  if mask==0xff00 then return (v&0x00ff)|(replacement<<8) end
  if mask==0x00ff then return (v&0xff00)|replacement end
 end)
end

local function sprite_position(slot)
 local a=sprite_ram+8*slot
 local x=mem:read_u16(a+4)&511
 local y=513-(mem:read_u16(a)&511)
 if x>=288 then x=x-512 end
 if y>=216 then y=y-512 end
 return x,y,mem:read_u16(a+2)&0x7ff
end

local function body_row(slot)
 local x,y,code=sprite_position(slot)
 if code~=0 and x>-16 and x<288 and y>-32 and y<216 then
  return {slot=slot,x=x,y=y}
 end
end

-- Bitmap projectiles are composited above sprites by the hardware. The
-- following routines own the projectiles that use entries in sprite RAM.
local projectile_sprites={[0x1ea72]=1,[0x1eb2a]=1,[0x1edec]=2}
local count=emu.item(items['0/m_sprite_num'])
local split=emu.item(items['0/m_sprite_pri'])
local undo,undo_split={},nil
local mark={}
emu.register_frame_done(function()
 for address,value in pairs(undo) do mem:write_u16(address,value) end
 undo={}
 if undo_split then split:write(0,undo_split);undo_split=nil end
 for i=1,2 do
  local p=mark[i]
  points[i]=p
  if p and opt.dot then draw(screen,p.x,p.y,i-1) end
 end
 mark={}
 if not opt.dot and opt.layer==false then return end
 coroutine.wrap(function()
  local delay=screen:time_until_pos(216)-0.0000001
  if delay<=0 or not emu.wait(delay) then return end
  local enabled=mem:read_u8(0xfc190)
  local body={}
  for i,p in ipairs(players) do
   if enabled&(1<<(i-1))~=0 then
    local first=mem:read_u16(p+4)//8
    local left,right=body_row(first),body_row(first+1)
    if left then body[#body+1]=left end
    if right then body[#body+1]=right end
    if left or right then
     local row=left or right
     local box=bounds_table+4*mem:read_u8(p+6)
     local dx=opt.small and small[3]+small[4]/2 or mem:read_u8(box+2)+mem:read_u8(box+3)/2
     local dy=opt.small and small[1]+small[2]/2 or mem:read_u8(box)+mem:read_u8(box+1)/2
     local x,y=row.x+dx-(left and 0 or 16),row.y+collision_y_bias-dy
     if x>=0 and x<288 and y>=0 and y<216 then mark[i]={x=x,y=y,slot=first} end
    end
   end
  end
  if opt.layer==false or #body==0 then return end
  local slots,front={},{}
  local length,original_split=count:read(0),split:read(0)
  local priority=original_split

  for actor=0xfc400,0xfd3c0,0x40 do
   local tiles=projectile_sprites[mem:read_u32(actor+4)]
   if tiles and mem:read_u16(actor)&0x8000~=0 and mem:read_u8(actor+0x17)&2~=0 then
    local first=mem:read_u16(actor+0x14)//8
    for n=first,math.min(first+tiles-1,length-1) do
     local x,y=sprite_position(n)
     for _,v in ipairs(body) do
      if n<v.slot and math.abs(x-v.x)<16 and math.abs(y-v.y)<32 then
       front[n]=true
       break
      end
     end
    end
   end
  end
  local promoted={}
  local used=0
  for i=0,length-1 do
   if front[i] then
    promoted[#promoted+1]=i
    if i<original_split then priority=priority-1 end
   else
    slots[used]=i;used=used+1
   end
  end
  if #promoted==0 then return end
  for _,slot in ipairs(promoted) do slots[used]=slot;used=used+1 end
  local words={}
  for i=0,length*4-1 do words[i]=mem:read_u16(sprite_ram+2*i) end
  for dest=0,length-1 do
   local src=slots[dest]
   for word=0,3 do
    local n=dest*4+word
    local data=words[src*4+word]
    if words[n]~=data then
     local address=sprite_ram+2*n
     undo[address]=words[n]
     mem:write_u16(address,data)
    end
   end
  end
  if priority~=original_split then undo_split=original_split;split:write(0,priority) end
  stats.layer=stats.layer+#promoted
 end)()
end)




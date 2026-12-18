-- Darius (World, three displays). Enemy and terrain collision already use
-- the ship's native point. This overlay follows that point on each monitor.
if _G.stg_darius then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(f:read('*a'))
f:close()
local machine=manager.machine
local mem=machine.devices[':maincpu'].spaces.program
local enemy=machine.devices[':cpub']
local sprites=enemy.spaces.program
local draw=dofile(folder..'/hitpoint_style.lua')
local players={0x82b7c,0x82bb0}
local screens={machine.screens[':lscreen'],machine.screens[':mscreen'],machine.screens[':rscreen']}
local points={}
_G.stg_darius={points=points,options=opt}
-- The lower sprite slots win overlapping pixels. Use the empty entries
-- ahead of the ship only when an actual enemy projectile reaches its hull.
local copies={}
local function spriteWords(address)
 return {sprites:read_u16(address),sprites:read_u16(address+2),sprites:read_u16(address+4),sprites:read_u16(address+6)}
end
local function writeSprite(address,words)
 for i,word in ipairs(words) do sprites:write_u16(address+(i-1)*2,word) end
end
local function overlaps(x,y,source)
 for _,p in ipairs(players) do
  local phase=mem:read_u16(p)
  if phase==2 or phase==3 then
   local hull=mem:read_u32(p+0x28)+0x38
   if source>hull and sprites:read_u16(hull+4)&0x1fff~=0 then
    local hx=mem:read_i16(p+0xa)
    local hy=224-mem:read_i16(p+0xe)
    if x<hx+16 and x+16>hx-16 and y<hy+8 and y+16>hy-8 then return true end
   end
  end
 end
 return false
end
local function promote(address,attributes)
 local words=spriteWords(address)
 if words[3]&0x1fff==0 then return end
 local x=words[2]&0x3ff
 if x>900 then x=x-1024 end
 local y=((256-words[1])&0x1ff)-16
 if y>392 then y=y-512 end
 if not overlaps(x,y,address) then return end
 for slot=0xe00100,0xe00130,8 do
  if not copies[slot] and sprites:read_u16(slot+4)&0x1fff==0 then
   local old=spriteWords(slot)
   words[4]=attributes
   copies[slot]={old=old,shot=words}
   writeSprite(slot,words)
   return
  end
 end
end
local function restore()
 for slot,copy in pairs(copies) do
  local current=spriteWords(slot)
  if current[1]==copy.shot[1] and current[2]==copy.shot[2] and current[3]==copy.shot[3] and current[4]==copy.shot[4] then
   writeSprite(slot,copy.old)
  end
 end
 copies={}
end
local regs=enemy.state
local projectileDrawCallers={[0x323c]=true,[0x2ae7a]=true}
_G.stg_darius.projectiles=sprites:install_write_tap(0xe00100,0xe00fff,'Darius enemy projectile priority',function(a,d)
 if a&7~=6 then return end
 local pc=regs.CURPC.value
 if pc==0xf5a6 and sprites:read_u32(regs.SP.value)==0x29e9e
   or pc==0xf560 and projectileDrawCallers[sprites:read_u32(regs.A6.value+4)] then
  promote(a-6,d)
 end
end)
emu.register_frame_done(function()
 restore()
 for i,p in ipairs(players) do
  points[i]=nil
  local phase=mem:read_u16(p)
  if phase==2 or phase==3 then
   local x,y=mem:read_i16(p+0x0a),224-mem:read_i16(p+0x0e)
   if x>=0 and x<864 and y>=0 and y<224 then
    points[i]={x=x,y=y}
    if opt.dot then
     for j,screen in ipairs(screens) do
      local localX=x-(j-1)*288
      if localX>=-4 and localX<292 then draw(screen,localX,y,i-1) end
     end
    end
   end
  end
 end
end)

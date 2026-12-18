-- Darius Gaiden (World). Keep the native player/enemy collision query
-- for attacks and pickups; narrow only incoming damage from that query.
if _G.stg_dariusg then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(f:read('*a'))
f:close()

local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem,regs=cpu.spaces.program,cpu.state
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local players={0x41b190,0x41b21a}
local taps,points,pending={},{},{}
local lastHp,failed={},{}
local queued,previous,older,visible={},{},{},{}
local frame=0
local attached,busy=false,false
local bullets,ships={},{}

local function read(a,b,name,callback)
 taps[#taps+1]=mem:install_read_tap(a&~3,b|3,name,callback)
end

local function read32(a) return (mem:read_i16(a)<<16)|mem:read_u16(a+2) end

local function signed16(v) return ((v&65535)~32768)-32768 end

local function actor_bounds(object)
 local x,y=mem:read_i16(object+0x14),mem:read_i16(object+0x18)
 return x+mem:read_i16(object+0x2c),x+mem:read_i16(object+0x2e),
        y+mem:read_i16(object+0x30),y+mem:read_i16(object+0x32)
end

local function signed12(v) return ((v&4095)~2048)-2048 end

local function order_bullets(pointer)
 local bank=pointer&0xff8000
 local candidates={}
 for slot in pairs(bullets) do
  if slot>=bank+0x310 and slot<pointer then
   local x=signed12(mem:read_u16(slot+4))+8
   local y=signed12(mem:read_u16(slot+6))+8
   for _,ship in pairs(ships) do
    if slot<ship.slot and ship.slot<pointer and ship.slot>=bank+0x310
       and math.abs(x-ship.x)<=25 and math.abs(y-ship.y)<=20 then
     candidates[#candidates+1]=slot
     break
    end
   end
  end
 end
 bullets={};ships={}
 table.sort(candidates)
 for _,slot in ipairs(candidates) do
  if pointer>=bank+0x3fe0 then break end
  for offset=0,12,4 do mem:write_u32(pointer+offset,mem:read_u32(slot+offset)) end
  mem:write_u16(slot,0)
  pointer=pointer+16
 end
 return pointer
end

local function attach()
 local stock,expanded={},{}
 if opt.small then
  local sides={[players[1]]=1,[players[2]]=2}
  read(0x41ace0,0x41b18f,'Darius Gaiden displayed core contact',function(_,object)
   if busy or regs.CURPC.value~=0xc6550 then return end
   local i=sides[regs.A0.value]
   local core=i and visible[i]
   if not core then return end
   local original=stock[i]
   if not original then
    original={signed16(regs.D1.value),signed16(regs.D2.value),signed16(regs.D3.value),signed16(regs.D4.value)}
    stock[i]=original
   end
   local x1,x2,y1,y2=table.unpack(original)
   local was_expanded=expanded[i]
   expanded[i]=false
   if object>=0x410060 and object<0x41b190 then
    busy=true
    if read32(object+0x28)>0 and mem:read_u8(object+0x34)&1==0 then
     x1,x2,y1,y2=core.x-1,core.x+1,core.y-1,core.y+1
     expanded[i]=true
    end
    busy=false
   end
   -- Restore the original rectangle for subsequent actors and pickups.
   if expanded[i] or was_expanded then
    regs.D1.value=(regs.D1.value&0xffff0000)|(x1&65535)
    regs.D2.value=(regs.D2.value&0xffff0000)|(x2&65535)
    regs.D3.value=(regs.D3.value&0xffff0000)|(y1&65535)
    regs.D4.value=(regs.D4.value&0xffff0000)|(y2&65535)
   end
  end)
 end
 for i,p in ipairs(players) do
  if opt.small then
   read(p+0x2c,p+0x2f,'Darius Gaiden native contact bounds',function()
    if not busy and regs.CURPC.value==0xc6528 and regs.A0.value==p then
     stock[i]=nil
     expanded[i]=false
    end
   end)
  end
  read(p+0x14,p+0x17,'Darius Gaiden native fuselage',function(_,d)
   if busy or regs.CURPC.value~=0x1324 or regs.A0.value~=p then return end
   busy=true
   local shape=mem:read_u32(p+0x10)
   if shape>=0x2a2b8 and shape<=0x2a3d0 and read32(p)==0xc7946 then
    local x,y=mem:read_i16(p+0x14),mem:read_i16(p+0x18)
    -- The stock terrain query uses the same centre within the fuselage.
    queued[i]={x=x+20,y=y+14,slot=regs.A1.value}
    ships[i]=queued[i]
   end
   busy=false
  end)

  if opt.small or opt.auto then
   local hp=p+0x24
   taps[#taps+1]=mem:install_write_tap(hp&~3,(hp+3)|3,'Darius Gaiden incoming damage',function(at,d,mask)
    if busy then return end
    local pc=regs.CURPC.value
    if pc==0xc699e and regs.A0.value==p then return end
    if pc~=0xc65f4 or regs.A0.value~=p then return end
    busy=true
    local original=read32(hp)
    local enemy,core=regs.A4.value,visible[i]
    if opt.small and core then
     local l,r,t,b=actor_bounds(enemy)
     if r<core.x-1 or l>core.x+1 or b<core.y-1 or t>core.y+1 then
      local unchanged=mem:read_u32(at)
      busy=false
      return unchanged
     end
    end
    if opt.auto and not failed[i] and not pending[i] and original>0 and regs.D6.value>0
       and mem:read_i16(p+0x50)==0
       and mem:read_i16(p+0x60)>0 and mem:read_u8(0x409d58)&1==0 then
     pending[i]={hp=original,bombs=mem:read_i16(p+0x60),frame=frame}
    end
    busy=false
   end)
  end

  if opt.auto then
   taps[#taps+1]=mem:install_write_tap((p+0x36)&~3,(p+0x39)|3,'Darius Gaiden hostile core contact',function()
    if busy or regs.CURPC.value~=0xc65d0 or regs.A0.value~=p or pending[i] or failed[i] then return end
    busy=true
    local threat=regs.A4.value
    local hp=read32(p+0x24)
    if hp>0 and read32(threat+0x28)>0 and mem:read_u8(threat+0x34)&1==0
       and mem:read_i16(p+0x50)==0 and mem:read_i16(p+0x60)>0 and mem:read_u8(0x409d58)&1==0 then
     pending[i]={hp=hp,bombs=mem:read_i16(p+0x60),frame=frame}
    end
    busy=false
   end)
  end
  if opt.auto then
   local input=i==1 and 0x402224 or 0x402228
   -- B is an active-low edge in this specific read, even if held physically.
   read(input,input+3,'Darius Gaiden emergency B edge',function(_,d)
    local event=pending[i]
    if not event and not failed[i] and regs.CURPC.value==0xc7994 and regs.A0.value==p and read32(p+0x24)<=0
       and mem:read_i16(p+0x60)>0 and mem:read_u8(0x409d58)&1==0 and lastHp[i] then
     event={hp=lastHp[i],bombs=mem:read_i16(p+0x60),frame=frame};pending[i]=event
    end
    if busy or not event or event.attempted or regs.CURPC.value~=0xc7994 or regs.A0.value~=p then return end
    busy=true
    local ready=mem:read_u8(0x409d58)&1==0
    busy=false
    if ready then event.attempted=true;return d&~0x00200000 end
   end)

   -- Keep the hit pending only after the game has started a black hole.
   -- The native bomb object debits stock on its next scheduler turn.
   local hp=p+0x24
   read(hp,hp+3,'Darius Gaiden pending native bomb debit',function(at,d)
    local event=pending[i]
    local pc=regs.CURPC.value
    if busy or (pc~=0xc7a96 and pc~=0xc7ad4) or regs.A0.value~=p then return end
    busy=true
    if not event and read32(hp)<=0 and lastHp[i] and mem:read_u8(0x409d58)&1~=0 then
     local value=lastHp[i]
     mem:write_u32(hp,value)
     busy=false
     if at==hp then return value end
     if at<hp then return (d&0xffff0000)|(value>>16) end
     return (d&0x0000ffff)|((value&65535)<<16)
    end
    if not event and not failed[i] and read32(hp)<=0 and lastHp[i] and mem:read_i16(p+0x60)>0
       and mem:read_i16(p+0x50)==0 and mem:read_u8(0x409d58)&1==0 then
     event={hp=lastHp[i],bombs=mem:read_i16(p+0x60),frame=frame};pending[i]=event
    end
    if not event then busy=false;return end
    busy=true
    local accepted=frame-event.frame<=2 and (not event.attempted or mem:read_u8(0x409d58)&1~=0)
    busy=false
    if not accepted then failed[i]=true;pending[i]=nil;return end
    if at==hp then return event.hp end
    if at<hp then return (d&0xffff0000)|(event.hp>>16) end
    return (d&0x0000ffff)|((event.hp&0xffff)<<16)
   end)

   local stock=p+0x60
   taps[#taps+1]=mem:install_write_tap(stock&~3,stock|3,'Darius Gaiden native bomb consumption',function(_,d)
    local event=pending[i]
    if not event or not event.attempted or regs.CURPC.value~=0xcaed6 or regs.A1.value~=p then return end
    local shift=stock&2==0 and 16 or 0
    if (d>>shift)&0xffff==event.bombs-1 then
     pending[i]=nil
     mem:write_u16(p+0x24,event.hp>>16)
     mem:write_u16(p+0x26,event.hp&65535)
    end
   end)
  end
 end
 -- Single-tile, damaging objects in the enemy projectile pools.
 read(0x4179e0,0x4194df,'Darius Gaiden enemy projectile sprites',function()
  if busy or regs.CURPC.value~=0x13d4 then return end
  local object=regs.A0.value
  if object<0x4179e0 or object>=0x4194e0 then return end
  busy=true
  if read32(object+0x28)>0 then bullets[regs.A1.value]=true end
  busy=false
 end)
 -- Move only overlapping bullets past the fuselage in the native list,
 -- before its usual end-of-list command is written.
 read(0x407360,0x407363,'Darius Gaiden enemy projectile order',function(_,pointer)
  if busy or regs.CURPC.value~=0x1462 then return end
  busy=true
  local tail=order_bullets(pointer)
  busy=false
  return tail
 end)
 attached=true
end

_G.stg_dariusg={options=opt,taps=taps,points=points,visible=function(i)return visible[i] end,pending=pending}
emu.register_frame_done(function()
 frame=frame+1
 if not attached then
  if read32(players[1])==0xc7946 or read32(players[2])==0xc7946 then attach() end
  return
 end
 local gx=signed12(mem:read_u16(0x600014))
 local gy=signed12(mem:read_u16(0x600016))
 local flip=mem:read_u16(0x60000a)&0x2000~=0
 for _,v in pairs(queued) do v.gx=gx;v.gy=gy;v.flip=flip end
 visible=older;older=previous;previous=queued;queued={}
 for i=1,2 do
  local hp=read32(players[i]+0x24)
  if hp>0 and read32(players[i])==0xc7946 then lastHp[i]=hp;if not pending[i] then failed[i]=nil end end
  if pending[i] and frame-pending[i].frame>2 then failed[i]=true;pending[i]=nil end
  points[i]=nil
  local core=visible[i]
  if core then
   local x,y=core.x+core.gx,core.y+core.gy
   if core.flip then x,y=512-x,256-y end
   x,y=x-46,y-24
   if x>=0 and x<320 and y>=0 and y<232 then
    points[i]={x=x,y=y}
    if opt.dot then draw(screen,x,y,i-1) end
   end
  end
 end
end)

-- Gunlock (World) submits the aircraft through the game's perspective
-- renderer. Collision uses the centre of the same buffered projection.
if _G.stg_gunlock then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(file:read('*a'))
file:close()

local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem,regs=cpu.spaces.program,cpu.state
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local players={0x404b14,0x404c14}
local taps,points={},{}
local queued,previous,older,visible={},{},{},{}
local attached=false
local busy=false
local function sign(v,n)
 local bit=1<<(n-1)
 return ((v&(bit*2-1))~bit)-bit
end

local bullets={}
local copies={[0x600000]={},[0x608000]={}}
local function move_enemy_bullets(bank)
 local old=copies[bank]
 for _,a in ipairs(old) do
  for offset=0,12,4 do mem:write_u32(a+offset,0) end
 end
 copies[bank]={}
 local sources={}
 for a in pairs(bullets) do
  if a>=bank+0x310 and a<bank+0x35e0 then
   local bx=sign(mem:read_u16(a+6),12)+8
   local by=sign(mem:read_u16(a+4),12)+8
   for _,p in pairs(queued) do
    if math.abs(bx-p.x)<=24 and math.abs(by-p.y)<=24 then
     sources[#sources+1]=a
     break
    end
   end
   bullets[a]=nil
  end
 end
 table.sort(sources)
 -- The native scene builder fills slots downward from 0x35e0.
 -- The following unused slots still belong to the same linear F3 list.
 local target=bank+0x35e0
 for _,a in ipairs(sources) do
  if target>=bank+0x3900 or mem:read_u32(target)~=0 or mem:read_u32(target+4)~=0
     or mem:read_u32(target+8)~=0 or mem:read_u32(target+12)~=0 then break end
  for offset=0,12,4 do mem:write_u32(target+offset,mem:read_u32(a+offset)) end
  mem:write_u16(a,0)
  copies[bank][#copies[bank]+1]=target
  target=target+16
 end
end

local function attach()
 for i,p in ipairs(players) do
  taps[#taps+1]=mem:install_write_tap(p+0x24,p+0x27,'Gunlock rendered aircraft centre',function(_,_,mask)
   if busy or regs.CURPC.value~=0x25f70 or regs.A4.value~=p or mask&0xffff0000==0 then return end
   busy=true
   local x,y=sign(regs.D0.value,16),sign(regs.D1.value,16)
   if x~=0x7ff and mem:read_u32(p+4)~=0x27084 then
    queued[i]={x=x,y=y,worldX=(x<<8)+mem:read_i32(0x40d698),worldY=y<<8}
   end
   busy=false
  end)
  if opt.small then
   local delta=i==1 and 0 or 0x2a
   local cmp={
    [0x258e0+delta]={'worldY',0x180},[0x258e6+delta]={'worldY',-0x180},
    [0x258ec+delta]={'worldX',0x180},[0x258f2+delta]={'worldX',-0x180},
    [i==1 and 0x2593e or 0x25962]={'worldX',-0x180},
    [i==1 and 0x25942 or 0x25966]={'worldX',0x180},
    [i==1 and 0x25946 or 0x2596a]={'worldY',-0x180},
    [i==1 and 0x2594a or 0x2596e]={'worldY',0x180},
   }
   taps[#taps+1]=mem:install_read_tap(p+0x40,p+0x5f,'Gunlock received-hit bounds',function()
    local core=visible[i]
    local bound=cmp[regs.CURPC.value]
    if core and bound then return (core[bound[1]]+bound[2])&0xffffffff end
   end)
  end
 end
 -- Record only the dedicated enemy-bullet emitter's completed tile.
 taps[#taps+1]=mem:install_read_tap(0x40e220,0x40e8df,'Gunlock enemy projectile emitter',function()
  if regs.CURPC.value==0x3cae0 then bullets[regs.A0.value-4]=true end
 end)
 taps[#taps+1]=mem:install_read_tap(0x40000c,0x40000f,'Gunlock front projectile sprites',function()
  if regs.CURPC.value~=0x2920c then return end
  local bank=regs.A0.value&0xff8000
  if copies[bank] then move_enemy_bullets(bank) end
 end)
 attached=true
end

_G.stg_gunlock={options=opt,taps=taps,points=points,visible=function(i)return visible[i] end}
emu.register_frame_done(function()
 if not attached then
  -- This board tests its complete work RAM at startup. Attach in gameplay.
  local state=mem:read_u32(players[1]+4)
  local state2=mem:read_u32(players[2]+4)
  if (state>=0x26d50 and state<=0x26f28) or (state2>=0x26d50 and state2<=0x26f28) then attach() end
  return
 end
 local gx=sign(mem:read_u16(0x600014),12)
 local gy=sign(mem:read_u16(0x600016),12)
 local flip=mem:read_u16(0x60000a)&0x2000~=0
 for _,v in pairs(queued) do v.gx=gx;v.gy=gy;v.flip=flip end
 visible=older;older=previous;previous=queued;queued={}
 for i=1,2 do
  points[i]=nil
  local core=visible[i]
  if core then
   local x,y=core.y+core.gx,core.x+core.gy
   if core.flip then x,y=512-x,256-y end
   x,y=x-46,y-31
   if x>=0 and x<320 and y>=0 and y<224 then
    points[i]={x=x,y=y}
    if opt.dot then draw(screen,x,y,i-1) end
   end
  end
 end
end)

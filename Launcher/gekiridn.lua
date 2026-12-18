-- Gekirindan (World). Native collision builds one player rectangle for
-- hostile projectiles and bodies, then reuses it for item pickup.
if _G.stg_gekiridn then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(file:read('*a'))
file:close()

local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem,regs=cpu.spaces.program,cpu.state
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local players={0x411bb4,0x4151f4}
local taps,points={},{}
local queued,previous,visible={},{},{}
local bodyShapes={}
for a=0x993a0,0x9942c,4 do bodyShapes[mem:read_u32(a)]=true end
local busy=false
local function read_tap(a,b,name,callback)
 taps[#taps+1]=mem:install_read_tap(a,b,name,callback)
end
local function signed12(v) return ((v&4095)~2048)-2048 end

for index,p in ipairs(players) do
 read_tap((p+22)&~3,(p+22)|3,'Gekirindan native fuselage',function()
  if busy or regs.CURPC.value~=0xa1de6 or regs.A6.value~=p then return end
  busy=true
  local art=mem:read_u32(p+2)
  if bodyShapes[art] and mem:read_u16(p)&0x8000~=0 and mem:read_u16(p+0x24)<=4 then
   local zoom=mem:read_u16(p+20)
   -- Descriptor words are rows, then columns. The narrow fighter uses three columns.
   local x=mem:read_i16(p+6)+mem:read_i16(p+14)+(mem:read_u16(art+2)*8*(256-(zoom&255)))//256
   local y=mem:read_i16(p+10)+mem:read_i16(p+16)+(mem:read_u16(art)*8*(256-(zoom>>8)))//256
   queued[index]={x=x,y=y}
  end
  busy=false
 end)

 if opt.small then
  local original
  read_tap(p,p+3,'Gekirindan hostile-only received rectangle',function()
   if busy or regs.A0.value~=p then return end
   local pc=regs.CURPC.value
   local core=visible[index]
   if pc==0xcf34a and core then
    original={regs.D0.value,regs.D1.value,regs.D2.value,regs.D3.value}
    regs.D0.value=(original[1]&0xffff0000)|((core.x+1+0x8000)&65535)
    regs.D1.value=(original[2]&0xffff0000)|((core.x-1+0x8000)&65535)
    regs.D2.value=(original[3]&0xffff0000)|((core.y-1+0x8000)&65535)
    regs.D3.value=(original[4]&0xffff0000)|((core.y+1+0x8000)&65535)
   elseif pc==0xcf45a and original then
    regs.D0.value,regs.D1.value,regs.D2.value,regs.D3.value=table.unpack(original)
    original=nil
   end
  end)
 end
 if opt.auto then
  local input=index==1 and 0x402224 or 0x402228
  local gate=index==1 and 0xa0e36 or 0xa1518
  -- Both contacts set bit 5 before the native B handler. A successful B
  -- consumes a bomb and clears the bit itself, before the death routine.
  read_tap(input,input+3,'Gekirindan native emergency B',function(_,d)
   if busy or regs.CURPC.value~=gate or regs.A6.value~=p then return end
   busy=true
   local hit=mem:read_u8(p)&0x20~=0
   busy=false
   if hit then return d&~0x00200000 end
  end)
 end
end

-- Enemy projectiles have their own object pool and submit to queue 6.
-- Queue 8 is in front of the ship's queue 7 in the F3 sprite framebuffer.
read_tap(0x41e3fc,0x41eb7b,'Gekirindan hostile projectile order',function(a,d)
 if busy or regs.CURPC.value~=0xa1de6 then return end
 local bullet=regs.A6.value
 if a~=((bullet+22)&~3) or d&65535~=6 then return end
 busy=true
 local x,y=mem:read_i16(bullet+6),mem:read_i16(bullet+10)
 for _,p in ipairs(players) do
  if mem:read_u16(p)&0x8000~=0 and math.abs(x-mem:read_i16(p+6))<=36 and math.abs(y-mem:read_i16(p+10))<=36
     and mem:read_u32(0x41bddc)+22<0x41bdda then
   busy=false
   return (d&0xffff0000)|8
  end
 end
 busy=false
end)

_G.stg_gekiridn={options=opt,taps=taps,visible=function(i)return visible[i] end,points=points}
emu.register_frame_done(function()
 local scrollX,scrollY=signed12(mem:read_u16(0x600014)),signed12(mem:read_u16(0x600016))
 local flip=mem:read_u16(0x60000a)&0x2000~=0
 for _,p in pairs(queued) do p.sx=scrollX;p.sy=scrollY;p.flip=flip end
 visible=previous;previous=queued;queued={}
 for i=1,2 do
  points[i]=nil
  local p=visible[i]
  if p then
   local x,y=p.x+p.sx,p.y+p.sy
   if p.flip then x,y=512-x,256-y end
   x,y=x-46,y-24
   if x>=0 and x<320 and y>=0 and y<232 then
    points[i]={x=x,y=y}
    if opt.dot then draw(screen,x,y,i-1) end
   end
  end
 end
end)

-- X Multiply (World, M81): native hull receive D/A tables and hardware sprite projection.
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'));local opt=require('json').parse(f:read('*a'));f:close()
local m=manager.machine
local cpu=m.devices[':maincpu'];local mem=cpu.spaces.program
local pc=cpu.state.CURPC or cpu.state.PC
local screen=m.screens[':screen'];local draw=dofile(dir..'/hitpoint_style.lua')
local buffer=emu.item(m.devices[':spriteram'].items['0/m_buffered'])
local flip=emu.item(m.devices[':'].items['0/m_flip_screen_x'])
local rep={taps={},point=nil,small={0,0},opt=opt}
_G.stg_xmultipl=rep
local function who()return (mem:read_u8(0x9c985)&2)~=0 and 2 or 1 end
local pcs={}
for _,q in ipairs({0x1325,0x13d3,0x1486,0x1539,0x15ec}) do
 pcs[q]=4;pcs[q+6]=2;pcs[q+12]=8;pcs[q+18]=6
end
pcs[0x1254]=4;pcs[0x125b]=2;pcs[0x1262]=8;pcs[0x1269]=6
local inspecting=false
if opt.small then
 rep.taps[1]=mem:install_read_tap(0x9cf9a,0x9d065,'X Multiply original damage to hull only',function(a,d,k)
  if not opt.small or inspecting or k~=0xffff or cpu.state.SS.value~=0x9c00 then return end
  local n=pc.value;local off=pcs[n]
  if not off then return end
  local b=n>=0x1254 and n<=0x1269 and 0x9cf98 or 0x9c000+cpu.state.IX.value
  if a~=b+off or mem:read_u16(b)~=0x1100 then return end
  inspecting=true
  local lo=off<=4 and b+2 or b+6
  local l,h=mem:read_i16(lo),mem:read_i16(lo+2)
  inspecting=false
  local mid=(l+h)//2
  local p=who();rep.small[p]=rep.small[p]+1
  return (mid+((off==2 or off==6) and -1 or 1)*0x40)&0xffff
 end)
end
local function body(slot,code,attr)
 return code>=1 and code<=9 and code&1==1 and attr&0xf00f==0x4008 and slot+8+2<buffer.count
    and buffer:read(slot+9)==code+1 and buffer:read(slot+10)&0xf00f==8
end
local function hostile(code,attr)
 -- The 0x0966/7 animation is the small hostile pellet emitted by the
 -- 0x488a/0x48ca native projectile family; player shots use other cells.
 return (code==0x0966 or code==0x0967) and attr&0xf00f==0xa
end
local function sprite(slot,code,attr)
 local h=1<<((attr>>12)&3);local w=1<<((attr>>14)&3)
 return {(buffer:read(slot+3)&0x3ff)-320,384-(buffer:read(slot)&0x1ff)-16*h,16*w,16*h}
end
local function overlap(a,b)
 return a[1]<b[1]+b[3] and b[1]<a[1]+a[3] and a[2]<b[2]+b[4] and b[2]<a[2]+a[4]
end
if opt.layer~=false then
 rep.layers=0
 -- ISR 00DF copies sprite RAM on OUT 4. CALL 00E1 pushes its return
 -- address immediately after that copy, before the following raster.
 rep.taps[#rep.taps+1]=mem:install_write_tap(0x9e000,0x9ffff,'X Multiply sprite DMA completed',function()
  if pc.value~=0xe1 or mem:read_u16(0x9cf98)~=0x1100 then return end
  local entries,solid,front={},{},{}
  local slot=0;local player
  while slot<buffer.count do
   local c,a=buffer:read(slot+1),buffer:read(slot+2)
   local n=4*(1<<((a>>14)&3))
   if slot+n>buffer.count then return end
   if body(slot,c,a) then player={slot=slot,bounds=sprite(slot,c,a)} end
   entries[#entries+1]={slot,n,c,a}
   slot=slot+n
  end
  if not player then return end
  for _,e in ipairs(entries) do
   local promote=e[1]<player.slot and hostile(e[3],e[4]) and overlap(player.bounds,sprite(e[1],e[3],e[4]))
   local xs=promote and front or solid;xs[#xs+1]=e
  end
  if #front==0 then return end
  local raw=buffer:read_block(0,buffer.count*2)
  for _,e in ipairs(front) do solid[#solid+1]=e end
  slot=0
  for _,e in ipairs(solid) do
   for o=0,e[2]-1 do
    local v=string.unpack('<I2',raw,2*(e[1]+o)+1)
    buffer:write(slot,v);slot=slot+1
   end
  end
  rep.layers=rep.layers+#front
 end)
end
emu.register_frame_done(function()
 rep.point=nil
 if mem:read_u16(0x9cf98)~=0x1100 or mem:read_u16(0x9d128)==0 then return end
 local i=0
 while i<buffer.count do
  local code,attr=buffer:read(i+1),buffer:read(i+2)
  if body(i,code,attr) then
   local X=(buffer:read(i+3)&0x3ff)-320+22
   local Y=384-(buffer:read(i)&0x1ff)-16+6.5
   if flip:read(0)~=0 then X=screen.width-X;Y=284-Y end
   if X>=0 and X<screen.width and Y>=0 and Y<screen.height then
    local p=who();rep.point={X,Y,p,i}
    if opt.dot then draw(screen,X,Y,p-1) end
   end
   return
  end
  i=i+4*(1<<((attr>>14)&3))
 end
end,'frame')


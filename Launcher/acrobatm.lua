-- Acrobat Mission (arcade). The program stores gameplay X on the raster Y axis.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'))
file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local pc=cpu.state.CURPC or cpu.state.PC
local mem=cpu.spaces.program
local screen=machine.screens[':screen']
local planes={0x89000,0x89a90}
local stocks={0x80256,0x80278}
local taps,points,slots={},{},{}
local protected_until,trying={},{}
local frame=0
_G.stg_acrobatm={taps=taps,points=points,slots=slots,consumed={0,0}}

-- Jet and Nova use the same anchor within their 32-by-32 flight sprites.
local core_raster_x,core_raster_y=17,16
local core_world_x,core_world_y=core_raster_y-16,core_raster_x-13
local function receiving(plane)
 if cpu.state.A5.value~=plane or mem:read_u16(plane+2)~=5 then return false end
 local enemy=cpu.state.A0.value
 return enemy>=0x8a5f0 and enemy<0x8bcb0 and (enemy-0x8a5f0)%0x68==0
end

for id,plane in ipairs(planes) do
 if opt.small then
  taps[#taps+1]=mem:install_read_tap(plane+8,plane+13,'Acrobat Mission received body center',function(a,v,mask)
   if mask~=0xffff then return end
   local instruction=pc.value
   if instruction==0x77d8 and a==plane+8 and receiving(plane) then return (v+core_world_x)&0xffff end
   if instruction==0x77f0 and a==plane+12 and receiving(plane) then return (v+core_world_y)&0xffff end
  end)
  taps[#taps+1]=mem:install_read_tap(plane+0x2c,plane+0x2f,'Acrobat Mission received body radius',function(_,_,mask)
   if mask==0xffff and (pc.value==0x77e4 or pc.value==0x77fc) and receiving(plane) then return 1 end
  end)
 end
 if opt.auto then
  taps[#taps+1]=mem:install_read_tap(plane+4,plane+5,'Acrobat Mission post-bomb protection',function(_,v)
   if frame>=(protected_until[id] or 0) then return end
   if pc.value==0x77c0 and receiving(plane) then return v|0x20 end
   if pc.value==0x7814 and receiving(plane) then return v|0x10 end
  end)
  taps[#taps+1]=mem:install_read_tap(stocks[id],stocks[id]+1,'Acrobat Mission automatic bomb call',function()
   if pc.value==0x3f428 then trying[id]=true
   elseif pc.value==0x3f436 then trying[id]=nil end
  end)
  taps[#taps+1]=mem:install_write_tap(stocks[id],stocks[id]+1,'Acrobat Mission native bomb debit',function()
   if pc.value==0xa4fe and trying[id] then
    protected_until[id]=frame+30
    stg_acrobatm.consumed[id]=stg_acrobatm.consumed[id]+1
   end
  end)
 end
end

if opt.auto then
 -- Both native received-contact paths return carry on hit. On a hit, call the
 -- original B-button routine, then suppress the hit only if it spent a pod.
 -- D0-D7/A0-A6 are restored so a rejected bomb follows the original caller.
 local hook=0x3f400
 local words={
  0x4eb9,0x0000,0x791e,        -- jsr projectile contact
  0x643e,                     -- bcc.s no hit
  0x082e,0x0000,0x0003,        -- btst #0,(3,A6): native invulnerability
  0x6630,                     -- bne.s return original hit
  0x6012,                     -- bra.s try bomb
  0x4e71,
  0x4eb9,0x0000,0x78de,        -- jsr enemy-body contact
  0x642a,                     -- bcc.s no hit
  0x6006,                     -- bra.s try bomb
  0x4e71,0x4e71,0x4e71,
  0x48e7,0xfffe,               -- movem.l D0-D7/A0-A6,-(A7)
  0x3e2c,0x0002,               -- move.w (2,A4),D7
  0x3f07,                     -- move.w D7,-(A7)
  0x4eb9,0x0000,0xa4ca,        -- jsr native bomb
  0x3e1f,                     -- move.w (A7)+,D7
  0xbe6c,0x0002,               -- cmp.w (2,A4),D7
  0x4cdf,0x7fff,               -- movem.l (A7)+,D0-D7/A0-A6
  0x6606,                     -- bne.s successful bomb
  0x44fc,0x0001,0x4e75,        -- move #1,CCR / rts
  0x44fc,0x0000,0x4e75,        -- move #0,CCR / rts
 }
 local sites={{0x815c,0x791e,0xf400},{0x8030,0x78de,0xf414}}
 for i=1,#words do assert(mem:read_u16(hook+(i-1)*2)==0xffff,'Unexpected Acrobat Mission ROM padding') end
 for _,site in ipairs(sites) do
  local address,before=table.unpack(site)
  assert(mem:read_u16(address)==0x4eb9 and mem:read_u16(address+2)==0
   and mem:read_u16(address+4)==before,'Unexpected Acrobat Mission collision call')
 end
 local active=false
 local function update_hook(enabled)
  if enabled==active then return end
  for i,word in ipairs(words) do mem:write_direct_u16(hook+(i-1)*2,enabled and word or 0xffff) end
  for _,site in ipairs(sites) do
   local address,before,after=table.unpack(site)
   mem:write_direct_u16(address+2,enabled and 3 or 0)
   mem:write_direct_u16(address+4,enabled and after or before)
  end
  active=enabled
 end
 -- This native interrupt increments the frame counter after the boot ROM checks.
 taps[#taps+1]=mem:install_write_tap(0x80020,0x80021,'Acrobat Mission completed startup',function()
  if pc.value==0x6c2 then update_hook(true) end
 end)
 -- Soft reset runs the original ROM checks again in the same emulator process.
 if emu.add_machine_reset_notifier then
  stg_acrobatm.reset=emu.add_machine_reset_notifier(function() update_hook(false) end)
 else
  emu.register_prestart(function() update_hook(false) end)
 end
end

emu.register_frame_done(function() frame=frame+1 end)
if opt.dot then
 local draw=dofile(folder..'/hitpoint_style.lua')
 local renderer=machine.devices[':']
 local sprites=emu.item(renderer.items['0/m_spriteram_old2'])
 local flip=emu.item(renderer.items['0/m_flip_screen_x'])
 local active_parts={[4]=true,[5]=true,[9]=true,[11]=true,[12]=true,[17]=true,[18]=true}
 local frames,records={},{}
 local function identity(extent,code,x,y,color)
  return string.pack('<I2I2I2I2I2',extent,code,x,y,color)
 end
 taps[#taps+1]=mem:install_write_tap(0x88000,0x88fff,'Acrobat Mission body sprite ownership',function(a,v,mask)
  if mask~=0xffff or a%16~=8 or pc.value~=0x3374 then return end
  local owner=cpu.state.A5.value
  local id=owner==planes[1] and 1 or owner==planes[2] and 2
  if not id or not active_parts[mem:read_u16(owner+2)] then return end
  local extent,code=mem:read_u16(a-6),mem:read_u16(a-2)
  if extent~=0x11 or code>0x31 then return end
  local slot=(a-0x88008)//2
  records[slot]={id,identity(extent,code,v,mem:read_u16(a+4),mem:read_u16(a+6))}
 end)
 emu.register_frame_done(function()
  for id,point in pairs(points) do draw(screen,point.x,point.y,id-1) end
  coroutine.wrap(function()
   local delay=screen:time_until_pos(240)-0.0000001
   if delay<=0 or not emu.wait(delay) then return end
   for id=1,2 do points[id],slots[id]=nil,nil end
   for slot=0x31*8,0x62*8,8 do
    if sprites:read(slot)&1~=0 then
     local x,y=sprites:read(slot+4),sprites:read(slot+6)
     local key=identity(sprites:read(slot+1),sprites:read(slot+3),x,y,sprites:read(slot+7))
     for _,generation in ipairs({records,frames[1] or {},frames[2] or {}}) do
      local owner=generation[slot]
      if owner and owner[2]==key then
       local id=owner[1]
       x=(x+core_raster_x)&0x1ff
       y=((y+core_raster_y)&0x1ff)-16
       -- ARCADE 0.262 reflects this NMK raster around its uncropped X origin.
       if flip:read(0)~=0 then x,y=(383-x)&0x1ff,223-y end
       if x>=0 and x<256 and y>=0 and y<224 then
        points[id],slots[id]={x=x,y=y},slot
       end
       break
      end
     end
    end
   end
   frames[2],frames[1],records=frames[1],records,{}
  end)()
 end)
end


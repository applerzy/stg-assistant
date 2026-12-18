-- US AAF Mustang (UPL parent set).
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'))
file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local pc=cpu.state.CURPC or cpu.state.PC
local mem=cpu.spaces.program
local screen=machine.screens[':screen']
local planes={0xf5000,0xf5100}
local taps,points={},{}
_G.stg_mustang={taps=taps,points=points}

local function patch(address,before,after)
 assert(mem:read_u16(address)==before,string.format('Unexpected Mustang program word at %X',address))
 mem:write_direct_u16(address,after)
end

-- Both flight sprites occupy a 32-by-32 tile group in their native slots.
local core_x,core_y=16,16
if opt.small then
 -- Enemy projectiles and collidable enemy bodies add their own radii.
 patch(0x1c82,0x5741,0x5541)
 patch(0x1c96,0x5d41,0x5541)
 patch(0x204c,0x5941,0x5541)
 patch(0x2060,0x5941,0x5541)
 local x_reads={[0x1c8e]=true,[0x2058]=true}
 local y_reads={[0x1c7a]=true,[0x2044]=true}
 for _,plane in ipairs(planes) do
  taps[#taps+1]=mem:install_read_tap(plane+0x40,plane+0x43,'Mustang received core position',function(a,v,mask)
   if mask~=0xffff then return end
   if a==plane+0x40 and x_reads[pc.value] then return (v+core_x-0x13)&0xffff end
   if a==plane+0x42 and y_reads[pc.value] then return (v+core_y-0x10)&0xffff end
  end)
 end
end

if opt.auto then
 -- Both received-hit branches start with MOVE.W #1,($3c,A5). At that point
 -- A5 belongs to the struck player. Run the native B initializer for that
 -- pilot and skip the native hit animation only if the stock decreases.
 local hook=0x8f00
 local words={
  0x4a6d,0x002a,             -- tst.w ($2a,A5): native stock
  0x673e,                    -- beq.s original hit
  0x4a6d,0x003e,             -- tst.w ($3e,A5): native bomb underway
  0x6638,                    -- bne.s original hit
  0x48e7,0xfffe,             -- movem.l D0-D7/A0-A6,-(A7)
  0x3f2d,0x002a,             -- move.w ($2a,A5),-(A7)
  0x2c4d,                    -- movea.l A5,A6: struck pilot
  0x2a7c,0x000f,0x7000,      -- movea.l #$f7000,A5: P1 bomb slots
  0xbdfc,0x000f,0x5000,      -- cmpa.l #$f5000,A6
  0x6704,                    -- beq.s start bomb
  0x4bed,0x0600,             -- lea ($600,A5),A5: P2 bomb slots
  0x7e00,                    -- moveq #0,D7: one native loop iteration
  0x4eb9,0x0000,0x1420,      -- jsr native B initializer
  0x3e1f,                    -- move.w (A7)+,D7: previous stock
  0xbe6e,0xff2a,             -- cmp.w (-$d6,A6),D7: native loop advanced A6
  0x4cdf,0x7fff,             -- movem.l (A7)+,D0-D7/A0-A6
  0x6708,                    -- beq.s original hit
  0x0697,0x0000,0x0030,      -- addi.l #$30,(A7): resume after the hit animation
  0x4e75,                    -- rts
  0x3b7c,0x0001,0x003c,      -- move.w #1,($3c,A5): original instruction
  0x4e75,                    -- rts
 }
 for i,word in ipairs(words) do patch(hook+(i-1)*2,0,word) end
 for _,address in ipairs({0x1ca8,0x2072}) do
  patch(address,0x3b7c,0x4eb9)
  patch(address+2,0x0001,0)
  patch(address+4,0x003c,hook)
 end
end

if opt.dot or opt.layer~=false then
 local renderer=machine.devices[':']
 local sprites=emu.item(renderer.items['0/m_spriteram_old2'])
 local flip=emu.item(renderer.items['0/m_flip_screen_x'])
 local draw=dofile(folder..'/hitpoint_style.lua')
 local first_bullet,last_bullet=0x30,0x4f
 local first_plane,last_plane=0x50,0x51
 local undo={}
 local function point(slot)
  local offset=slot*8
  if sprites:read(offset)&1==0 then return end
  local code=sprites:read(offset+3)
  if code~=0x600 and code~=0x604 and code~=0x608 then return end
  local x=(sprites:read(offset+4)+core_x)&0x1ff
  local y=((sprites:read(offset+6)+core_y)&0x1ff)-16
  if flip:read(0)~=0 then x,y=(383-x)&0x1ff,223-y end
  if x<256 and y>=0 and y<224 then return {x=x,y=y} end
 end
 local function raise_bullets()
  -- The native DMA builder at $3c52 copies one actor per sprite slot.
  -- $f3000..$f4f00 map to the enemy-projectile slots in this range.
  local data=sprites:read_block(first_bullet*16,(last_plane-first_bullet+1)*16)
  local order,bullets,targets={},{},{}
  for slot=first_bullet,last_plane do
   local offset=(slot-first_bullet)*16
   if string.unpack('<I2',data,offset+1)&1~=0 then
    local list=slot<=last_bullet and bullets or order
    list[#list+1]=offset
    targets[#targets+1]=slot
   end
  end
  for _,offset in ipairs(bullets) do order[#order+1]=offset end
  for i,offset in ipairs(order) do
   local dest=targets[i]
   if dest~=first_bullet+offset//16 then
    for j=0,7 do
     local index=dest*8+j
     undo[index]=sprites:read(index)
     sprites:write(index,string.unpack('<I2',data,offset+j*2+1))
    end
   end
  end
 end
 emu.register_frame_done(function()
  for index,value in pairs(undo) do sprites:write(index,value) end
  undo={}
  if opt.dot then for id,p in pairs(points) do draw(screen,p.x,p.y,id-1) end end
  coroutine.wrap(function()
   local delay=screen:time_until_pos(240)-0.0000001
   if delay<=0 or not emu.wait(delay) then return end
   if opt.dot then
    for slot=first_plane,last_plane do points[slot-first_plane+1]=point(slot) end
   end
   if opt.layer~=false then raise_bullets() end
  end)()
 end)
end

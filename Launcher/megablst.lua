-- Mega Blast: keep attacks/pickups intact; contract received player collision.
if _G.stg_megablst then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]');local json=require('json')
local f=assert(io.open(os.getenv('STG_OPTIONS')));local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC
local players={0x201050,0x201ff0};local taps,points={},{};local busy=false
local items=manager.machine.devices[':'].items
local sprites=emu.item(assert(items['0/m_spriteram_buffered']))
local function visible_core(p)
 local index=(mem:read_u32(p+0x73a)&0xffff)//2
 local x,y=sprites:read(index+2)&0xfff,sprites:read(index+3)&0xfff
 if x>=0x800 then x=x-0x1000 end;if y>=0x800 then y=y-0x1000 end
 return x+24,y+16
end
local callers={[0x4954]=true,[0x7970]=true,[0x7978]=true}
if opt.small then
 local received_positions={[0x4944]=true,[0x494a]=true,[0x793e]=true,[0x7944]=true,
  [0x1b25a]=true,[0x1b26e]=true,[0x1b2ae]=true,[0x1b2c2]=true,
  [0x1c33e]=true,[0x1c37e]=true,[0x226b4]=true,[0x226b8]=true,[0x227c0]=true,[0x227c4]=true}
 for _,p in ipairs(players) do taps[#taps+1]=mem:install_read_tap(p+0x48,p+0x4b,'Mega Blast received collision follows the visible native body',function(at)
  if busy or not received_positions[pc.value] then return end
  busy=true;local x,y=visible_core(p);busy=false;return (at==p+0x48 and x or y)&0xffff
 end) end
 taps[#taps+1]=mem:install_read_tap(0x562c,0x5633,'Mega Blast received player core',function(at,d)
  if busy then return end;local p=cpu.state.A6.value;if p~=players[1] and p~=players[2] then return end
  busy=true;local received=callers[mem:read_u32(cpu.state.SP.value)];busy=false
  if received then return (at==0x562c or at==0x5632) and 2 or 0xfffe end
 end)
 -- The point attack has its own 32px player box. The wall/large-field attacks
 -- combine that player box with an attack extent: remove only the 14px player
 -- padding on each side, preserving the attack's original size and placement.
 local operands={
  {0x1b260,16,2},{0x1b268,32,4},{0x1b274,16,2},{0x1b27c,32,4},
  {0x1b2b4,16,2},{0x1b2bc,32,4},{0x1b2c8,16,2},{0x1b2d0,32,4},
  {0x1c344,32,18},{0x1c384,32,18},
  {0x226be,32,18},{0x226c8,96,68},{0x226d4,192,178},{0x226e0,416,388},
  {0x227ca,32,18},{0x227d4,96,68},{0x227e0,192,178},{0x227ec,416,388}
 }
 for _,v in ipairs(operands) do assert(mem:read_u16(v[1])==v[2],string.format('Unexpected Mega Blast collision operand at %X',v[1]));mem:write_direct_u16(v[1],v[3]) end
end
local flip=emu.item(assert(items['0/m_sprites_flipscreen']));local sx=emu.item(assert(items['0/m_sprites_master_scrollx']));local sy=emu.item(assert(items['0/m_sprites_master_scrolly']))
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local function signed(v)return v>=0x80000000 and v-0x100000000 or v end
_G.stg_megablst={options=opt,players=players,taps=taps,points=points,visible_core=visible_core}
emu.register_frame_done(function()
 busy=true
 for i,p in ipairs(players) do
  points[i]=nil
  if mem:read_u8(p+0xe)&2~=0 and mem:read_u8(p)&0x40==0 then
   local flipped=flip:read(0)~=0
   local x,y=visible_core(p)
   x=x+signed(sx:read(0))-(flipped and -3 or 3)-96
   y=y+signed(sy:read(0))
   if flipped then x=319-x;y=255-y end;y=y-16
   if x>=0 and x<screen.width and y>=0 and y<screen.height then points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end end
  end
 end
 busy=false
end)

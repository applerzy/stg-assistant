-- The two Neo Geo Aero Fighters games use separate program revisions.
if _G.stg_sonicwi then return end
local cfg=({
 sonicwi2={
  players={0x10e412,0x10e474},flags=0x24,state=0x66,y=0x32,box=0x46,count=0x4b,stock=0x44,disabled=4,input=2,damage_pc=0x24660,bomb_input_pc=0x2477a,
  consume_pcs={[0x2478a]=true},bomb_pool=0x10e3e2,
  projectile_list=0x10e3d6,projectile_type=0x2a25c,actor_next=4,actor_type=0x10,sprite=0x36,
  target_x={0x6774,0x683c,0x697a,0x6ad2},target_y={0x6798,0x6860,0x699e,0x6af2},
  target_w={0x6780,0x6848,0x6986,0x6ade},target_h={0x67a2,0x686a,0x69a8,0x6afc},
  source_x={0x6764,0x682c,0x696a,0x6ac2},source_y={0x676a,0x6832,0x6970,0x6ac8},
  source_w={0x678a,0x6852,0x6990,0x6ae6},source_h={0x67ac,0x6874,0x69b2,0x6b04},
 },
 sonicwi3={
  players={0x10e872,0x10e8c8},flags=0x26,state=0x62,y=0x34,box=0x48,count=0x4d,stock=0x48,stock_byte=true,
  disabled=0x3c,input=0,damage_pc=0x2894a,bomb_input_pc=0x28a58,consume_pcs={[0x28b02]=true,[0x28b38]=true},
  bomb_pool=0x10e852,projectile_list=0x10e846,projectile_type=0x2c598,actor_next=6,actor_type=0x12,sprite=0x38,
  target_x={0x5efc,0x5fc2,0x6108,0x6262},target_y={0x5f20,0x5fe6,0x612c,0x6282},
  target_w={0x5f08,0x5fce,0x6114,0x626e},target_h={0x5f2a,0x5ff0,0x6136,0x628c},
  source_x={0x5eec,0x5fb2,0x60f8,0x6252},source_y={0x5ef2,0x5fb8,0x60fe,0x6258},
  source_w={0x5f12,0x5fd8,0x611e,0x6276},source_h={0x5f34,0x5ffa,0x6140,0x6294},
 }
})[emu.romname()]
assert(cfg)
local json=require('json')
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu']
local mem=cpu.spaces.program
local pc=cpu.state.CURPC or cpu.state.PC
local screen=manager.machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local taps,points,protection={},{},{}
local stats={narrowed={0,0},attempts={0,0},consumed={0,0}}
local pending,busy,frame={},false,0
_G.stg_sonicwi={stats=stats,points=points,taps=taps}

local function player_index(actor)
 if actor<0x100000 or actor>=0x110000 then return end
 for i,root in ipairs(cfg.players) do
  if mem:read_u32(root)==actor then return i end
 end
end

local function inner_size(size)
 return math.min(size,4)
end

local function inset(size)
 return (size-inner_size(size))//2
end

if opt.small then
 local geometry={}
 for _,side in ipairs({'target','source'}) do
  for axis,field in pairs({x=6,y=4,w=6,h=4}) do
   local reg=side=='target' and 'A0' or 'A5'
   for _,address in ipairs(cfg[side..'_'..axis]) do
    geometry[address]={reg=reg,offset=(axis=='x' or axis=='y') and (field-4) or field,size=field}
   end
  end
 end
 taps[#taps+1]=mem:install_read_tap(0x200000,0x2fffff,'Aero Fighters received body geometry',function(a,d)
  local field=geometry[pc.value]
  if busy or not field then return end
  busy=true
  local actor=cpu.state[field.reg].value
  local side=player_index(actor)
  local value
  if side then
   local rect=a-field.offset
   if rect>=0x200000 and rect+7<0x300000 then
    stats.narrowed[side]=stats.narrowed[side]+1
    value=field.size==field.offset and inner_size(d) or (d+inset(mem:read_u16(rect+field.size)))&0xffff
   end
  end
  busy=false
  return value
 end)
end

if opt.auto then
 taps[#taps+1]=mem:install_read_tap(0x100000,0x10ffff,'Aero Fighters native bomb on received hit',function(a,d,mask)
  if busy then return end
  local address=pc.value
  if address~=cfg.damage_pc and address~=cfg.bomb_input_pc then return end
  busy=true
  local actor=cpu.state.A5.value
  local input=cpu.state.A1.value+cfg.input
  local shift=(1-(input&1))*8
  local value
  if address==cfg.damage_pc and a==actor+cfg.flags and mask&0xff00~=0 then
   local side=player_index(actor)
   if side then
    local p=cfg.players[side]
    local hit=d&0x0800~=0
    if pending[side]==actor then
     -- Native bomb creation never reached its resource write. Return the
     -- deferred hit on the next native player update.
     pending[side]=nil
     value=d|0x0800
    elseif hit and (protection[actor] or 0)>frame then
     mem:write_u8(actor+cfg.flags,(d>>8)&0xf7)
     mem:write_u16(actor+0x58,mem:read_u16(actor+0x5a))
     value=d&~0x0800
    elseif hit and (cfg.stock_byte and mem:read_u8(p+cfg.stock) or mem:read_u16(p+cfg.stock))>0 and mem:read_u8(p+cfg.disabled)&8==0 then
     local pool=mem:read_u32(cfg.bomb_pool)
     if pool>=0x100000 and pool+0x17<0x110000 and mem:read_u16(pool+0x16)<mem:read_u16(pool+0x14) then
      pending[side]=actor
      stats.attempts[side]=stats.attempts[side]+1
      value=d&~0x0800
     end
    end
   end
  elseif address==cfg.bomb_input_pc and a==(input&~1) then
   local side=player_index(actor)
   if side and pending[side]==actor then value=d|(0x20<<shift) end
  end
  busy=false
  return value
 end)
 for i,p in ipairs(cfg.players) do
  taps[#taps+1]=mem:install_write_tap(p+cfg.stock,p+cfg.stock+1,'Aero Fighters native bomb inventory',function()
   local actor=pending[i]
   if busy or not cfg.consume_pcs[pc.value] or not actor or cpu.state.A5.value~=actor then return end
   busy=true
   mem:write_u8(actor+cfg.flags,mem:read_u8(actor+cfg.flags)&0xf7)
   mem:write_u16(actor+0x58,mem:read_u16(actor+0x5a))
   protection[actor]=frame+30
   stats.consumed[i]=stats.consumed[i]+1
   pending[i]=nil
   busy=false
  end)
 end
end

local layer = dofile(folder..'/sonicwi_layers.lua')
if opt.layer~=false then layer(cfg,mem,screen,taps,stats) end

emu.register_frame_done(function()
 frame=frame+1
 for actor,deadline in pairs(protection) do
  if frame>=deadline then protection[actor]=nil end
 end
 if not opt.dot then return end
 busy=true
 for i,p in ipairs(cfg.players) do
  points[i]=nil
  local actor=mem:read_u32(p)
  if actor>=0x100000 and actor+0x67<0x110000 and mem:read_u8(actor+cfg.flags)&0x10==0 then
   local state=mem:read_u16(actor+cfg.state)
   if state==1 or state==3 then
    local y,x=mem:read_i16(actor+cfg.y),mem:read_i16(actor+cfg.y+2)
    local box=mem:read_u32(actor+cfg.box)
    if box>=0x200000 and box+7<0x300000 and mem:read_u8(actor+cfg.count)>0 then
     y=y+mem:read_i16(box)+mem:read_u16(box+4)//2
     x=x+mem:read_i16(box+2)+mem:read_u16(box+6)//2
    end
    x=x-(320-screen.width)//2;y=-y-16
    if x>=0 and y>=0 and x<screen.width and y<screen.height then
     points[i]={x=x,y=y};draw(screen,x,y,i-1)
    end
   end
  end
 end
 busy=false
end)


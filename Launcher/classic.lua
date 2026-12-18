local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local json=require('json')
local function read(path) local f=assert(io.open(path,'rb'));local s=f:read('*a');f:close();return json.parse(s) end
local cfg=assert(read(folder..'/classic.json')[emu.romname()])
local opt=read(assert(os.getenv('STG_OPTIONS')))
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program
local pcstate=cpu.state.CURPC or cpu.state.PC or cpu.state.rPC
local screen;for _,s in pairs(manager.machine.screens) do screen=s;break end
local draw=dofile(folder..'/hitpoint_style.lua')
local frame=0;local taps={};local pending={};local restoring=false;local reading=false
local stats={hits={0,0},failed={0,0},small={0,0}}
local function value(a,size) return size==4 and mem:read_u32(a) or size==2 and mem:read_u16(a) or mem:read_u8(a) end
local function write(a,size,v) if size==2 then mem:write_u16(a,v) else mem:write_u8(a,v) end end
local function player_base(p) return p.pointer and mem:read_u16(p.pointer)+(p.pointer_offset or 0) or p.base end
local function stock_address(p)
 local d=cfg.defence
 return p.stock_address or (d.stock_pointer and mem:read_u32(p.base+d.stock_pointer) or p.base)+d.stock
end
local function hurt_record(p)
 local a=mem:read_u32(p.base+cfg.hurt_table.pointer)
 a=a+mem:read_i16(a+mem:read_u16(p.base+4))
 return a+mem:read_i16(a+mem:read_u16(p.base+6))
end
local function ready()
 if not cfg.ready then return true end
 local r=cfg.ready;local address=r.address
 if r.pointer_offset then address=mem:read_u16(address)+r.pointer_offset+r.offset end
 local current=value(address,r.size)
 return (r.mask and current&r.mask or current)==r.value
end
local function blade_node(p)
 local large=mem:read_u32(p.base+0x2c)
 if large<0x80000000 or large>=0x80400000 then return end
 local render=mem:read_u32(large+0x30)
 if render<0x80000000 or render>=0x80400000 then return end
 local node=mem:read_u32(render+0x34)+0xa0
 if node<0x80000000 or node>=0x80400000 then return end
 return node
end
local body_frames={{},{},{}};local body_positions={}
local body_buffer
if cfg.native_bounds then
 body_buffer=emu.item(manager.machine.devices[':'].items['0/m_cps2_buffered_obj'])
 for i,p in ipairs(cfg.players) do
  taps[#taps+1]=mem:install_read_tap(p.base+0x40,p.base+0x43,'Dimahoo primary sprite anchor',function(a,d,mask)
   if reading or a~=p.base+0x40 or pcstate.value~=0x3462 then return end
   reading=true
   local description=mem:read_u32(p.base+0x40)
   local offsets=mem:read_u32(description+6)
   local x=mem:read_i16(p.base+0x30)
   local y=mem:read_i16(p.base+0x32)-mem:read_i16(cfg.native_bounds.camera)
   body_frames[1][i]={slot=(cpu.state.A4.value&0x1fff)//2,x=x,y=y,
    tile_x=(x+mem:read_i16(offsets))&0x3ff,tile_y=(y+mem:read_i16(offsets+2))&0x3ff,
    code=mem:read_u16(description+10)}
   reading=false
  end)
 end
end
local function rendered_body(i)
 for _,generation in ipairs(body_frames) do
  local p=generation[i]
  if p and body_buffer:read(p.slot)&0x3ff==p.tile_x and body_buffer:read(p.slot+1)&0x3ff==p.tile_y and body_buffer:read(p.slot+2)==p.code then return p.x,p.y end
 end
 -- Native invincibility blinks omit the sprite. Keep its point on the same
 -- delayed coordinates rather than dropping the overlay on those frames.
 local p=body_positions[2] and body_positions[2][i]
 if p then return p[1],p[2] end
end
local patched=false
local function patch()
 for _,p in ipairs(cfg.patches or {}) do
  for n=1,#p.before,2 do assert(mem:read_u8(p.address+(n-1)//2)==tonumber(p.before:sub(n,n+1),16),'Unsupported collision code') end
  for n=1,#p.after,2 do mem:write_direct_u8(p.address+(n-1)//2,tonumber(p.after:sub(n,n+1),16)) end
 end
 patched=true
end
if opt.small and not cfg.ready then patch() end
local auto_patched=false
local function patch_auto()
 for _,p in ipairs(cfg.auto_patches or {}) do
  local space=p.space and cpu.spaces[p.space] or mem
  for n=1,#p.before,2 do assert(space:read_u8(p.address+(n-1)//2)==tonumber(p.before:sub(n,n+1),16),'Unsupported native bomb code') end
  for n=1,#p.after,2 do
   local address=p.address+(n-1)//2;local byte=tonumber(p.after:sub(n,n+1),16)
   space:write_direct_u8(address,byte)
   if p.mirror_program then mem:write_direct_u8(address,byte) end
  end
 end
 auto_patched=true
end
if opt.auto and not cfg.ready then patch_auto() end
if cfg.bullet_priority then
 local sprites=emu.item(manager.machine.devices[':spriteram'].items['0/m_buffered'])
 local fields={0,1,2,3,0x1c}
 taps[#taps+1]=mem:install_read_tap(0x38,0x38,'Flying Tiger enemy bullet priority',function(a,d,mask)
  if reading or pcstate.value~=0x38 then return end
  -- The native VBlank interrupt starts after the video latch has copied RAM.
  -- Change only the five renderer fields in that latch; actor RAM stays intact.
  local latched=sprites:read_block(0,0x800)
  for target=0,63 do
   local source=(target<16 and target+48 or target-16)*32
   for _,offset in ipairs(fields) do sprites:write(target*32+offset,latched:byte(source+offset+1)) end
  end
 end)
end
if opt.small and cfg.hurt_table then
 local allowed={};for _,pc in ipairs(cfg.hurt_table.pcs) do allowed[pc]=true end
 taps[#taps+1]=mem:install_read_tap(cfg.hurt_table.first,cfg.hurt_table.last,'Native player hurtbox tables',function(a,d,mask)
  if reading or not allowed[pcstate.value] then return end
  reading=true
  for i,p in ipairs(cfg.players) do
   local r=cpu.state.A5.value==p.base and hurt_record(p) or a+1
   while r<=a and mem:read_u16(r)~=0 do
    if a==r or a==r+4 then reading=false;stats.small[i]=stats.small[i]+1;return math.max(1,d//3) end
    r=r+8
   end
  end
  reading=false
 end)
end
if opt.small and cfg.offset_box then
 local allowed={};for _,pc in ipairs(cfg.offset_box.pcs) do allowed[pc]=true end
 taps[#taps+1]=mem:install_read_tap(cfg.offset_box.first,cfg.offset_box.last,'19XX native player rectangle',function(a,d,mask)
  if reading or not allowed[pcstate.value] then return end
  reading=true
  for i,p in ipairs(cfg.players) do
   local r=cfg.offset_box.first+mem:read_u16(p.base+0x3a)
   if cpu.state.A4.value==p.base and a>=r and a<r+8 then
    local offset=a-r;local dimension=r+(offset//4)*4
    local inset=mem:read_u16(dimension+2)//3
    reading=false;stats.small[i]=stats.small[i]+1
    return (d+(offset%4==0 and inset or -2*inset))&0xffff
   end
  end
  reading=false
 end)
end
if opt.small and cfg.leo_box then
 local allowed={};for _,pc in ipairs(cfg.leo_box.pcs) do allowed[pc]=true end
 taps[#taps+1]=mem:install_read_tap(0x20000,0x2ffff,'Leo player hurt rectangle',function(a,d,mask)
  if reading or not allowed[pcstate.value] then return end
  reading=true
  for i,p in ipairs(cfg.players) do
   if cpu.state.BP.value==(p.base&0xffff) then
    local pointer=mem:read_u16(p.base+0x10)
    local r=0x20000+mem:read_u16(0x10000+pointer-2)
    if a>=r and a<r+8 then
     local offset=a-r;local dimension=r+4+(offset%4)
     local inset=mem:read_u16(dimension)//3
     reading=false;stats.small[i]=stats.small[i]+1
     return (d+(offset<4 and inset or -2*inset))&0xffff
    end
   end
  end
  reading=false
 end)
end
if opt.small and cfg.thresholds then
 local allowed={};for _,pc in ipairs(cfg.thresholds.pcs) do allowed[pc]=true end
 taps[#taps+1]=mem:install_read_tap(0xf000,0xffff,'Gun Smoke player contact thresholds',function(a,d,mask)
  if reading or not allowed[pcstate.value] then return end
  reading=true
  local item=(pcstate.value==0xfea or pcstate.value==0xffa) and mem:read_u8(cpu.state.IX.value+0x0a)~=0
  reading=false
  if item then return end
  stats.small[1]=stats.small[1]+1;return math.max(1,d//3)
 end)
end
if opt.small and cfg.contact_box then
 local offsets={ [0x8800]=true,[0x8812]=true };local widths={ [0x8808]=true,[0x881b]=true }
 taps[#taps+1]=mem:install_read_tap(0x10000,0x1ffff,'Mr Heli native contact rectangle',function(a,d,mask)
  if reading then return end
  local pc=pcstate.value
  if not offsets[pc] and not widths[pc] then return end
  reading=true
  -- V30 can split an unaligned word across two masked bus reads.
  -- Rebuild the native operand at ES:SI, then replace only its accessed bytes.
  local root=(cpu.state.DS1.value<<4)+cpu.state.IX.value
  local vertical=pc==0x8812 or pc==0x881b
  local operand=root+(vertical and 4 or 0)+(widths[pc] and 2 or 0)
  local original=mem:read_u16(operand)
  local width=mem:read_u16(root+(vertical and 6 or 2))
  reading=false
  local inset=width//3
  local changed=(original-inset*(offsets[pc] and 1 or 2))&0xffff
  local result=d
  for byte=0,1 do
   local shift=(operand+byte-a)*8
   if shift>=0 and shift<16 and (mask&(0xff<<shift))~=0 then
    result=(result&~(0xff<<shift))|(((changed>>(8*byte))&0xff)<<shift)
   end
  end
  stats.small[1]=stats.small[1]+1
  return result
 end)
end
if opt.small and cfg.native_bounds then
 local primary={};for _,pc in ipairs(cfg.native_bounds.primary_pcs) do primary[pc]=true end
 local secondary={};for _,pc in ipairs(cfg.native_bounds.secondary_pcs) do secondary[pc]=true end
 for i,p in ipairs(cfg.players) do
  local function narrow(first,last,is_primary)
   taps[#taps+1]=mem:install_read_tap(p.base+first,p.base+last,'Dimahoo native hurt bounds',function(a,d,mask)
    if reading then return end
    local pc=pcstate.value
    if is_primary then
     if not primary[pc] or cpu.state.A6.value~=p.base then return end
    elseif not secondary[pc] or cpu.state.A0.value~=p.base then return end
    reading=true
    -- The primary rectangle also serves charge attacks. Only narrow its
    -- ordinary hurt shape; the secondary rectangle always holds the body.
    local hurt=mem:read_u32(p.base+cfg.native_bounds.hurt_pointer)
    if is_primary and mem:read_u32(p.base+0x44)~=hurt then reading=false;return end
    local offset=a-p.base-first
    local pair=p.base+first+(offset//4)*4
    local lo=mem:read_i16(pair);local hi=mem:read_i16(pair+2)
    local inset=(hi-lo)//3
    local centre=cfg.native_bounds.centres[mem:read_u16(p.base+0x88)+1]
    local shift=centre[offset<4 and 2 or 1]
    reading=false
    stats.small[i]=stats.small[i]+1
    return (d+(offset%4==0 and inset or -inset)+shift)&0xffff
   end)
  end
  narrow(8,15,true);narrow(0x108,0x10f,false)
 end
end
for i,p in ipairs(cfg.players) do
 if opt.small and cfg.byte_extents then
  local allowed={};for _,pc in ipairs(cfg.byte_extents.pcs) do allowed[pc]=true end
  taps[#taps+1]=mem:install_read_tap(p.base+6,p.base+9,'Flying Tiger player hurtbox',function(a,d,mask)
   if reading or not allowed[pcstate.value] or cpu.state.IX.value~=p.base then return end
   reading=true
   local item=(mem:read_u8(cpu.state.IY.value+4)&0x10)~=0
   local offset=a-p.base;local first=p.base+(offset<8 and 6 or 8)
   local inset=(mem:read_u8(first+1)-mem:read_u8(first))//3
   reading=false
   if item then return end
   stats.small[i]=stats.small[i]+1
   return d+(offset%2==0 and inset or -inset)-(offset>=8 and (cfg.byte_extents.y_shift or 0) or 0)
  end)
 end
 if opt.small and cfg.extents then
  local allowed={};for _,pc in ipairs(cfg.extents.pcs) do allowed[pc]=true end
  taps[#taps+1]=mem:install_read_tap(p.base+cfg.extents.offset,p.base+cfg.extents.offset+7,'STG hurt rectangle',function(a,d,mask)
   if reading or not allowed[pcstate.value] then return end
   reading=true
   local offset=a-p.base-cfg.extents.offset;local pair=p.base+cfg.extents.offset+(offset//4)*4
   local inset=math.floor((mem:read_i16(pair)+mem:read_i16(pair+2))/3)
   reading=false;stats.small[i]=stats.small[i]+1
   return (d-inset)&0xffff
  end)
 end
 if opt.small and cfg.bounds then
  for _,pair in ipairs(cfg.bounds) do
   taps[#taps+1]=mem:install_write_tap(p.base+pair[2],p.base+pair[2]+1,'STG native rectangle bounds',function(a,d,mask)
    if restoring then return end
    local first=mem:read_i16(p.base+pair[1]);local last=d&0xffff;if last>=0x8000 then last=last-0x10000 end
    local inset=math.floor(math.abs(last-first)/3);if inset==0 then return end
    local direction=first<last and 1 or -1
    restoring=true;mem:write_u16(p.base+pair[1],first+direction*inset);restoring=false
    stats.small[i]=stats.small[i]+1;return (last-direction*inset)&0xffff
   end)
  end
 end
 if opt.auto and cfg.defence then
  local def=cfg.defence;local button
  for _,f in pairs(manager.machine.ioport.ports[p.port].fields) do if f.mask==(p.button or def.button) then button=f end end
  assert(button,'Native bomb button not found')
  local flag=p.base+(def.flag or 0)
  taps[#taps+1]=mem:install_write_tap(flag,flag+(def.flag_size or 2)-1,'STG native bomb request',function(a,d,mask)
   if restoring or (d&mask&def.hit)==0 or def.active and (d&def.active)==0 or (value(flag,def.flag_size or 2)&def.hit)~=0 then return end
   if pending[i] then return d&~def.hit end
   if def.busy and value(def.busy.address,def.busy.size)~=0 then return end
   if p.busy_address and mem:read_u8(p.busy_address)~=0 then return end
   if value(stock_address(p),def.stock_size)==0 or value(p.base+def.inv,def.inv_size)~=0 then return end
   pending[i]={deadline=frame+3,stock=value(stock_address(p),def.stock_size),button=button}
   stats.hits[i]=stats.hits[i]+1;button:set_value(1);write(p.base+def.inv,def.inv_size,3)
   return d&~def.hit
  end)
 end
end
_G.stg_classic={config=cfg,taps=taps,stats=stats,pending=pending,inspecting=function() return reading end}
emu.register_frame_done(function()
 frame=frame+1
 -- Overlay/housekeeping reads must never be mistaken for native CPU accesses.
 reading=true
 if opt.small and not patched and ready() then patch() end
 if opt.auto and not auto_patched and ready() then patch_auto() end
 for i,p in ipairs(cfg.players) do
  local request=pending[i]
  if request then
   local def=cfg.defence
   if frame>=request.deadline-1 then request.button:set_value(0) end
   if frame>=request.deadline then
    pending[i]=nil
    if value(stock_address(p),def.stock_size)>=request.stock and value(p.base+def.inv,def.inv_size)<=3 then
     stats.failed[i]=stats.failed[i]+1;restoring=true
     local flag=p.base+(def.flag or 0)
     write(p.base+def.inv,def.inv_size,0);write(flag,def.flag_size or 2,value(flag,def.flag_size or 2)|def.hit);restoring=false
    end
   end
  end
  if opt.dot then
   local base=player_base(p)
   local alive=base~=p.pointer_offset
   if alive and p.active then
    local current=value(base+p.active.offset,p.active.size)
    if p.active.values then
     alive=false;for _,v in ipairs(p.active.values) do if v==current then alive=true;break end end
    elseif p.active.minimum then alive=current>=p.active.minimum and current<=p.active.maximum
    else alive=(current&p.active.mask)==p.active.value end
   end
   if p.health then alive=alive and mem:read_i16(base+p.health)>0 end
   if p.pointer then alive=alive and mem:read_u16(base)~=0 end
   if p.marker then alive=alive and value(base+p.marker.offset,p.marker.size)==p.marker.value end
   if alive then
    local x,y
    if cfg.blade then
     local node=blade_node(p)
     if node and (mem:read_u16(node+0x0a)&0x8000)~=0 then x=mem:read_i16(node+0x44);y=mem:read_i16(node+0x46) end
    elseif cfg.offset_box then
     local r=cfg.offset_box.first+mem:read_u16(base+0x3a)
     x=mem:read_u16(base+0x24)+mem:read_i16(r+4)+mem:read_u16(r+6)/2
     y=mem:read_u16(base+0x20)+mem:read_i16(r)+mem:read_u16(r+2)/2-mem:read_u16(cfg.offset_box.camera)
    elseif cfg.byte_extents then
     local logical_x=mem:read_u8(base+2)+(mem:read_u8(base+6)+mem:read_u8(base+7))/2
     local logical_y=mem:read_u8(base+3)+((mem:read_u8(base+1)&0x10)~=0 and 256 or 0)-(mem:read_u8(base+8)+mem:read_u8(base+9))/2
     if opt.small then logical_y=logical_y+(cfg.byte_extents.y_shift or 0) end
     x=logical_y+(cfg.byte_extents.render_shift or 0)-64;y=logical_x-8
    elseif cfg.hurt_table then
     local r=hurt_record(p)
     x=(mem:read_u16(base+p.x)+mem:read_i16(r+2))/p.scale
     y=((mem:read_u16(base+p.y)+mem:read_i16(r+6)-mem:read_u16(cfg.hurt_table.camera))&0xffff)/p.scale
    elseif cfg.extents then
     local r=base+cfg.extents.offset
     x=(mem:read_i16(base+p.x)+(mem:read_i16(r)-mem:read_i16(r+2))/2)/p.scale
     y=(mem:read_i16(base+p.y)+(mem:read_i16(r+4)-mem:read_i16(r+6))/2)/p.scale
    elseif cfg.native_bounds then
     local bx,by=rendered_body(i)
     if bx then
      local r=mem:read_u32(base+cfg.native_bounds.hurt_pointer)
      x=bx+mem:read_i16(r+6)+mem:read_u16(r+8)/2-(p.x_offset or 0)
      y=by+mem:read_i16(r+2)+mem:read_u16(r+4)/2-(p.y_offset or 0)
      if opt.small then
       local centre=cfg.native_bounds.centres[mem:read_u16(base+0x88)+1]
       x=x+centre[1];y=y+centre[2]
      end
     end
    elseif p.rect then
     x=(mem:read_i16(base+p.rect[1])+mem:read_i16(base+p.rect[2]))/2-(p.x_offset or 0)
     y=(mem:read_i16(base+p.rect[3])+mem:read_i16(base+p.rect[4]))/2-(p.y_offset or 0)
     if p.y_origin then y=p.y_origin-y end
    elseif p.x then
     x=value(base+p.x,p.coord_size or 2)/(p.scale or 1)+(p.dx or 0)-(p.x_offset or 0)
     y=value(base+p.y,p.coord_size or 2)/(p.scale or 1)+(p.dy or 0)-(p.y_offset or 0)
     if p.y_origin then y=p.y_origin-y end
     if p.swap then x,y=y,x end
    end
    if x and x>=0 and y>=0 and x<screen.width and y<screen.height then draw(screen,x,y,i-1) end
   end
  end
 end
 if cfg.native_bounds then
  table.insert(body_frames,1,{});table.remove(body_frames,4)
  local positions={}
  for i,p in ipairs(cfg.players) do positions[i]={mem:read_i16(p.base+0x30),mem:read_i16(p.base+0x32)-mem:read_i16(cfg.native_bounds.camera)} end
  table.insert(body_positions,1,positions);if #body_positions>2 then table.remove(body_positions) end
 end
 reading=false
end)

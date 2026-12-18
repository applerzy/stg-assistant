-- Native collision and defence for the fourth batch. Original archives are untouched.
if _G.stg_batch4 then return end
local json=require('json')
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local function read(path) local f=assert(io.open(path,'rb'));local v=json.parse(f:read('*a'));f:close();return v end
local cfg=assert(read(folder..'/batch4.json')[emu.romname()]);local opt=read(assert(os.getenv('STG_OPTIONS')))
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC or cpu.state.PC
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local taps,points,pending,buttons,retry,other_buttons={},{},{},{},{},{};local busy=false;local frame=0
local stats={small={0,0},auto={0,0},accepted={0,0},failed={0,0}}
local function side(base)
 if cfg.roster_slots then
  local r=cfg.roster_slots
  if base<r.first or base>=r.first+r.count*r.stride or (base-r.first)%r.stride~=0 then return end
  local owner=mem:read_u16(base)&0x3000
  if owner==0x1000 or owner==0x2000 then local i=owner//0x1000;cfg.players[i]=base;return i end
  return
 end
 for i,p in ipairs(cfg.players) do if base==p then return i end end
end
local function signed(v,bits) local s=1<<(bits-1);return v>=s and v-(s<<1) or v end
local function rt(first,last,name,fn)
 taps[#taps+1]=mem:install_read_tap(first,last,name,function(a,d,mask)
  if busy then return end;busy=true;local r=fn(a,d,mask);busy=false;return r
 end)
end
local function wt(first,last,name,fn)
 taps[#taps+1]=mem:install_write_tap(first,last,name,function(a,d,mask)
  if busy then return end;busy=true;local r=fn(a,d,mask);busy=false;return r
 end)
end
local function stock(i)
 local p=cfg.players[i]
 if cfg.kind=='old' then return mem:read_u16(p+0x2c)
 elseif cfg.kind=='batrider' then return mem:read_u16(p+0x112)
 elseif cfg.kind=='garegga' then return mem:read_u8(p+0xea)*40+mem:read_u8(p+0xec)
 elseif cfg.kind=='v60' then return mem:read_u8(p+0x78)*16+mem:read_u8(p+0x77)
 else return mem:read_u8(0x60bda29+i) end
end
if opt.auto and cfg.kind~='batrider' then
 for i=1,2 do
  other_buttons[i]={}
  for _,f in pairs(manager.machine.ioport.ports[cfg.ports[i]].fields) do
   if f.mask==cfg.buttons[i] then buttons[i]=f
   elseif cfg.kind=='v60' and (f.mask==8 or f.mask==2) then other_buttons[i][#other_buttons[i]+1]=f end
  end
  assert(buttons[i],'Native bomb button is unavailable')
 end
end
local function request(i,contact)
 if pending[i] then return true end
 if not opt.auto or frame<(retry[i] or 0) or stock(i)==0 then return false end
 pending[i]={stock=stock(i),deadline=frame+3,contact=contact};stats.auto[i]=stats.auto[i]+1
 for _,f in ipairs(other_buttons[i] or {}) do f:set_value(0) end
 buttons[i]:set_value(1);return true
end
local function hurt_record(p)
 local a=mem:read_u32(p+0xa);a=a+mem:read_i16(a+mem:read_u16(p+0x14))
 return a+mem:read_i16(a+mem:read_u16(p+0x16))
end
if cfg.kind=='old' then
 if opt.small then
  local pcs={};for _,n in ipairs(cfg.body_pcs) do pcs[n]=true end
  rt(cfg.table_first,cfg.table_last,'Native player body cells',function(a,d)
   local i=side(cpu.state.A6.value);if not i or not pcs[pc.value] then return end
   local offset=({[cfg.body_pcs[1]]=0,[cfg.body_pcs[2]]=2,[cfg.body_pcs[3]]=4,[cfg.body_pcs[4]]=6})[pc.value]
   local first=a-offset;local axis=offset<4 and first or first+4
   local hi=mem:read_i16(axis+(offset<4 and 2 or 0));local lo=mem:read_i16(axis+(offset<4 and 0 or 2))
   local inset=(hi-lo)//3;stats.small[i]=stats.small[i]+1
   return (signed(d,16)+((offset==0 or offset==6) and inset or -inset))&0xffff
  end)
 end
 if opt.auto then
 local actors=cfg.players
 if cfg.roster_slots then actors={};for n=0,cfg.roster_slots.count-1 do actors[#actors+1]=cfg.roster_slots.first+n*cfg.roster_slots.stride end end
 for _,p in ipairs(actors) do
  wt(p,p+1,'Native received-contact bomb request',function(a,d,mask)
   local i=side(p)
   if not i or d&mask&0x80==0 or mem:read_u16(p)&0x8000==0 or mem:read_u16(p+0x2a)~=0 then return end
   if request(i,{flag=d&0xff}) then return d&~0x80 end
  end)
 end end
elseif cfg.kind=='batrider' or cfg.kind=='garegga' then
 if opt.small then
  local pcs={};for _,n in ipairs(cfg.body_pcs) do pcs[n]=true end
  rt(cfg.table_first,cfg.table_last,'Native player received-body radii',function(a,d)
   local i=side(cpu.state.A5.value);if not i or not pcs[pc.value] then return end
   local r=hurt_record(cfg.players[i]);if a<r or a>=r+8 or (a-r)%4~=0 then return end
   stats.small[i]=stats.small[i]+1;return d==0 and 0 or math.max(1,d//3)
  end)
 end
 if opt.auto and cfg.kind=='garegga' then for i,p in ipairs(cfg.players) do
  rt(p+0xf0,p+0xf1,'Native bomb before received damage',function(a,d,mask)
   if pc.value~=0x28ecc or d&0xff00~=0 then return end
   if request(i,{flags=mem:read_u16(p),state=mem:read_u16(p+0x14)}) then return d|0x100 end
  end)
 end end
elseif cfg.kind=='v60' then
 if opt.small then
  local offsets={[0xe42bab]=0,[0xe42bae]=2,[0xe42bb1]=4,[0xe42bb4]=6}
  rt(0xe3ee4e,0xe3ffff,'Change Air Blade native body cells',function(a,d,mask)
   local i=side(cpu.state.R23.value);local off=offsets[pc.value];if not i or not off or mem:read_u32(0xb534)==cfg.players[i] then return end
   local first=mem:read_u32(cfg.players[i]+0x2c);local cell=first+off
   local function u16(at) return mem:read_u8(at)|(mem:read_u8(at+1)<<8) end
   local width=u16(first+(off%4==0 and 4 or 6));local inset=width//3
   local original=u16(cell)
   local operand=off<4 and (signed(original,16)+inset)&0xffff or math.max(1,original-2*inset)
   local result=d
   for j=0,1 do
    local at=a+j;local shift=j*8
    if at>=cell and at<cell+2 and mask&(255<<shift)~=0 then
     result=(result&~(255<<shift))|(((operand>>((at-cell)*8))&255)<<shift)
    end
   end
   stats.small[i]=stats.small[i]+1
   return result
  end)
 end
 if opt.auto then for i,p in ipairs(cfg.players) do
  -- Rear-position bombs clear nearby bullets without granting invincibility.
  -- Observe the real incoming queue early enough for the native clearing effect;
  -- health, collision results and invincibility remain entirely native.
  rt(p+0x3a,p+0x3b,'Native rear-position bullet clearing',function(a,d)
   if pc.value~=0xe3d98a or cpu.state.R23.value~=p or d==0 or mem:read_u32(0xb534)==p or mem:read_u8(p+0x75)~=0 then return end
   if mem:read_u16(p+0x68)~=0 or mem:read_u16(p+0x62)~=0 or mem:read_u16(p+0x72)~=0 or mem:read_u16(0x25c4)~=0 then return end
   local left=mem:read_i16(p+0x3c)-12;local top=mem:read_i16(p+0x3e)-12
   local right=mem:read_i16(p+0x40)+12;local bottom=mem:read_i16(p+0x42)+12
   local first=cpu.state.R20.value;local count=cpu.state.R19.value
   for n=0,count-1 do local b=mem:read_u32(first+n*4)
    if mem:read_u32(b+0x30)>0 and mem:read_i16(b+0x40)>=left and mem:read_i16(b+0x3c)<=right and mem:read_i16(b+0x42)>=top and mem:read_i16(b+0x3e)<=bottom then request(i,{});break end
   end
  end)
 end end
elseif cfg.kind=='stv' then
 if opt.small then
  local pcs={};for i,n in ipairs(cfg.body_pcs) do pcs[n]=(i-1)%3 end
  wt(cfg.nodes_first,cfg.nodes_last,'Soukyugurentai native received-body bounds',function(a,d)
   local i=side(cpu.state.R4.value);local axis=pcs[pc.value];if not i or axis==nil then return end
   local source=cpu.state.R5.value;local local_centre=(mem:read_i32(source+axis*4)+mem:read_i32(source+axis*4+12))/2
   local centre=mem:read_i32(cfg.players[i]+0x34+axis*4)+local_centre
   stats.small[i]=stats.small[i]+1
   return math.floor(centre+(signed(d,32)-centre)/3)&0xffffffff
  end)
 end
 if opt.auto then for i,p in ipairs(cfg.players) do
  rt(p+0x98,p+0x9b,'Native bomb before received damage',function(a,d,mask)
   if pc.value~=0x601af68 or (d>>8)&255~=0 or mem:read_u16(p+0x7e)==0 then return end
   if request(i,{damage=mem:read_u16(p+0x7e),flag=mem:read_u8(p+0x9b)}) then return d|0x100 end
  end)
 end end
end

local body_frames={{},{},{}};local current_bodies={};local gp,buffer,flip
if opt.dot and (cfg.kind=='batrider' or cfg.kind=='garegga') then
 local gp_tag=manager.machine.devices[':gp9001'] and ':gp9001' or ':gp9001_0' -- MAME 0.289 / ARCADE 0.262 device names
 gp=assert(manager.machine.devices[gp_tag],'GP9001 video device is unavailable')
 buffer=cfg.kind=='batrider' and emu.item(gp.items['0/'..gp_tag..':spriteram']) or emu.item(manager.machine.devices[gp_tag..':spriteram'].items['0/m_buffered'])
 flip=emu.item(gp.items['0/m_sp.flip'])
 rt(cfg.graphics_first,cfg.graphics_last,'Native player drawing projection',function(a,d)
  if pc.value~=cfg.render_pc then return end
  local p=cpu.state.A6.value;local i=side(p);if not i or current_bodies[i] then return end
  local source=a;local x=cpu.state.D0.value&0xffff;local y=cpu.state.D1.value&0xffff
  local r=hurt_record(p)
  current_bodies[i]={words={(mem:read_u16(source)+cpu.state.D5.value)&0xffff,mem:read_u16(source+2),(mem:read_u16(source+4)+x)&0xffff,(mem:read_u16(source+6)+y)&0xffff},
   x=((x+mem:read_i16(r+2))&0xffff)/128,y=((y+mem:read_i16(r+6))&0xffff)/128}
 end)
end
local patched=false
local function patch_auto()
 if patched or not opt.auto or cfg.kind~='batrider' then return end
 if mem:read_u16(cfg.players[1])&0x8000==0 and mem:read_u16(cfg.players[2])&0x8000==0 then return end
 for _,p in ipairs(cfg.auto_patches) do
  for n=1,#p.before,2 do assert(mem:read_u8(p.address+(n-1)//2)==tonumber(p.before:sub(n,n+1),16),'Unsupported native Batrider code') end
 end
 for _,p in ipairs(cfg.auto_patches) do
  for n=1,#p.after,2 do mem:write_direct_u8(p.address+(n-1)//2,tonumber(p.after:sub(n,n+1),16)) end
  for n=1,#p.after,2 do assert(mem:read_u8(p.address+(n-1)//2)==tonumber(p.after:sub(n,n+1),16),'Native Batrider code was not updated') end
 end
 patched=true;stats.native_auto=true
end
_G.stg_batch4={config=cfg,taps=taps,stats=stats,points=points,pending=pending,bodies=body_frames,inspecting=function() return busy end}
emu.register_frame_done(function()
 frame=frame+1;busy=true;patch_auto()
 if cfg.roster_slots then local r=cfg.roster_slots;for n=0,r.count-1 do side(r.first+n*r.stride) end end
 for i,p in ipairs(cfg.players) do
  local q=pending[i]
  if q then
   if cfg.kind=='garegga' and not q.started and mem:read_u16(p)&0x1000~=0 then q.started=true;q.deadline=frame+20;buttons[i]:set_value(0) end
   -- Sorcer Striker samples P1 after this callback; an early release can
   -- vanish before its input latch sees B. Keep B down until acceptance/timeout.
   if frame>=q.deadline-1 and emu.romname()~='sstriker' then buttons[i]:set_value(0) end
   if stock(i)<q.stock then
    stats.accepted[i]=stats.accepted[i]+1;pending[i]=nil;buttons[i]:clear_value();for _,f in ipairs(other_buttons[i] or {}) do f:clear_value() end
   elseif frame>=q.deadline then
    stats.failed[i]=stats.failed[i]+1;pending[i]=nil;retry[i]=frame+30;buttons[i]:clear_value();for _,f in ipairs(other_buttons[i] or {}) do f:clear_value() end
    if cfg.kind=='old' then mem:write_u16(p,mem:read_u16(p)|q.contact.flag)
    elseif cfg.kind=='garegga' then
     mem:write_u16(p,mem:read_u16(p)&0xf1ff);mem:write_u16(p+0x14,mem:read_u16(p+0x14)|0x10)
     mem:write_u16(p+0x16,0);mem:write_u8(p+0xdd,0);mem:write_u8(p+0xde,0);mem:write_u8(p+0xf0,255)
    elseif cfg.kind=='stv' then mem:write_u16(p+0x7e,math.max(q.contact.damage,mem:read_u16(p+0x7e)));mem:write_u8(p+0x9b,q.contact.flag) end
   end
  end
  points[i]=nil;local x,y,alive
  if cfg.kind=='old' then
   alive=mem:read_u16(p)&0x8000~=0 and (not cfg.roster_slots or side(p)==i)
   local table=mem:read_u32(cfg.body_table+mem:read_u16(p+0x14)*4)+2
   x=(mem:read_u16(p+8)+(mem:read_i16(table+4)+mem:read_i16(table+6))/2)/128-96
   y=(mem:read_u16(p+10)+(mem:read_i16(table)+mem:read_i16(table+2))/2)/128-136
  elseif cfg.kind=='v60' then
   local state=mem:read_u32(p+4)
   alive=state~=0 and state~=4 and mem:read_i32(p+0x34)>0 and mem:read_u8(p+0x185)>0 and mem:read_u32(0xb534)~=p
   local cx=(mem:read_i16(p+0x3c)+mem:read_i16(p+0x40))/2
   local cy=(mem:read_i16(p+0x3e)+mem:read_i16(p+0x42))/2
   -- Native collision bounds are already in the rotated game's screen space.
   -- Convert to the unrotated Lua surface once; do not mirror the other axis.
   x=screen.width-1-cy;y=cx-mem:read_i16(0x15ca)
  elseif cfg.kind=='stv' then
   -- The active actor remains visible during both normal and special attacks.
   -- +98 selects its native action, not whether the player exists.
   alive=mem:read_u8(p)==0x11
   x=mem:read_i16(p+0x1c)+screen.width/2;y=mem:read_i16(p+0x1e)+screen.height/2
  else
   alive=mem:read_u16(p)&0x8000~=0
   local body
   for _,generation in ipairs(body_frames) do
    local candidate=generation[i]
    if candidate then for slot=0,0x3fc,4 do
     local match=true;for n=1,4 do if buffer:read(slot+n-1)~=candidate.words[n] then match=false;break end end
     if match then body=candidate;break end
    end end
    if body then break end
   end
   if body then
    -- D0/D1 are the game's projected collision origin. Model sprite offsets
    -- already compensate for GP9001 scrolling; subtracting it here a second
    -- time displaced the dot from the native received body.
    x=body.x%512;y=body.y%512
    local f=flip:read(0);if f&0x1000~=0 then x=320-x end;if f&0x2000~=0 then y=240-y end
   end
  end
  if alive and x and x>=0 and y>=0 and x<screen.width and y<screen.height then
   points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end
  end
 end
 if gp then table.insert(body_frames,1,current_bodies);table.remove(body_frames,4);current_bodies={} end
 busy=false
end)

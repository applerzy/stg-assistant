-- Seibu native received-contact filtering and native bomb input.
if _G.stg_batch5 then return end
local json=require('json');local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local function read(path) local f=assert(io.open(path,'rb'));local r=json.parse(f:read('*a'));f:close();return r end
local cfg=assert(read(folder..'/batch5.json')[emu.romname()]);local opt=read(assert(os.getenv('STG_OPTIONS')))
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC or cpu.state.PC
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local taps,points,pending,buttons,retry,contacts={},{},{},{},{},{};local busy=false;local frame=0
local stats={small={0,0},auto={0,0},accepted={0,0},failed={0,0}}
local function side(p) for i,b in ipairs(cfg.players) do if p==b then return i end end end
local function tap(m,kind,a,b,name,fn)
 local function call(at,d,mask) if busy then return end;busy=true;local r=fn(at,d,mask);busy=false;return r end
 taps[#taps+1]=kind=='r' and m:install_read_tap(a,b,name,call) or m:install_write_tap(a,b,name,call)
end
local function dxbullet(at,code)
 -- Match the actual active hostile shot actor's tile range and palette.
 -- Object slots 0x7270..0xa2d0 are in 0x70-byte steps until the next RAM table.
 if at&0x3fc0~=0xc0 then return false end
 for a=0x7270,0xa2d0,0x70 do
  if mem:read_u16(a+0x54)>0 and mem:read_u16(a+0x50)==0x930c and mem:read_u16(a+0x60)==at then
   local base=mem:read_u16(a+0x64)
   if base~=0 and code>=base and code<=base+2 then return true end
  end
 end
 return false
end
local function dxship(at,code)
 local pal=at&0x3f
 return (pal==0xd or pal==0xe) and at&0x3fc0==0x11c0 and code>=0x914 and code<=0x924 and code&3==0
end
local function dxorder()
 if opt.layer==false then return end
 local base=0xc000
 local first
 local other,hostile={},{}
 for i=0,511 do
  local a=base+i*8;local at=mem:read_u16(a);local code=mem:read_u16(a+2)
  local xx=mem:read_u16(a+4);local yy=mem:read_u16(a+6)
  if at==0 and code==0 and xx==0 and yy==0 then break end
  if not first and dxship(at,code) then first=a end
  if first then
    local list=dxbullet(at,code) and hostile or other
    list[#list+1]={at,code,xx,yy}
  end
 end
 if not first or #hostile==0 then return end
 local a=first
 -- The Seibu raw sprite renderer gives earlier entries priority within a layer.
 -- With a stable partition, every non-hostile sprite keeps its relative order and attributes.
 for _,list in ipairs({hostile,other}) do for _,e in ipairs(list) do
  for j=1,4 do mem:write_u16(a+2*(j-1),e[j]) end
  a=a+8
 end end
end
local function stock(i)
 local a=cfg.stock[i]
 if cfg.kind=='cop' then local n=0;for j=0,6 do if mem:read_u8(a+j)~=0 then n=n+1 end end;return n end
 return mem:read_u8(a)
end
if opt.auto then for i=1,2 do
 for _,f in pairs(assert(manager.machine.ioport.ports[cfg.ports[i]]).fields) do if f.mask==cfg.buttons[i] then buttons[i]=f end end
 assert(buttons[i],'Native bomb input is unavailable')
end end
local function request(i)
 if pending[i] then return true end
 if cfg.bomb_busy and (mem:read_u16(cfg.bomb_busy)~=0 or mem:read_u32(cfg.bomb_lock)&2~=0) then return false end
 if not opt.auto or stock(i)==0 or frame<(retry[i] or 0) then return false end
 local p=cfg.players[i]
 if cfg.kind=='cop' and mem:read_u16(mem:read_u16(p+0xe)+2)~=0 then return false end
 pending[i]={stock=stock(i),deadline=frame+4}
 buttons[i]:set_value(1);stats.auto[i]=stats.auto[i]+1;return true
end
local function signed(v) v=v&0xffff;return v>=0x8000 and v-0x10000 or v end
local received={};for _,p in ipairs(cfg.received_pcs or {}) do received[p]=true end
local cop;local native_memory;local video_flip
local dxbuf=cfg.crop_x and emu.item(manager.machine.devices[':spriteram'].items['0/m_buffered'])
if dxbuf then tap(mem,'w',0x68e,0x68f,'Japanese DX hostile sprite draw order',function() dxorder() end) end
local function dxpoints()
 local p={}
 for i=0,0x7fc,4 do
  local at=dxbuf:read(i);local code=dxbuf:read(i+1)
  local pal=at&0x3f
  if dxship(at,code) then
   local id=pal-0xc
   local x=signed(dxbuf:read(i+2))+16
   local y=signed(dxbuf:read(i+3))+16
   if x>=0 and x<screen.width and y>=0 and y<screen.height then p[id]={x,y} end
  end
 end
 return p
end

if cfg.kind=='spi' then
 for i,p in ipairs(cfg.players) do
  tap(mem,'r',p+0x24,p+0x2b,'Seibu native received-body bounds',function(a,d,mask)
   if cpu.state.EBP.value~=p or not received[pc.value] then return end
   local other=cpu.state.EAX.value
   if other>0 and other<0x40000 and (emu.romname()=='viprp1' and mem:read_u16(other+0x36) or mem:read_u32(other+0x2c))>0 then contacts[i]={other=other,player=p,pc=pc.value} end
   if not opt.small then return end
   local result=d
   for off=0x24,0x2a,2 do
    local at=p+off;local shift=(at-a)*8
    if shift>=0 and shift<32 and mask&(0xffff<<shift)~=0 then
     local axis=off&2;local lo=mem:read_i16(p+0x24+axis);local hi=mem:read_i16(p+0x28+axis)
     local inset=(hi-lo)//3;local v=(off<0x28 and lo+inset or hi-inset)&0xffff
     result=(result&~(0xffff<<shift))|(v<<shift);stats.small[i]=stats.small[i]+1
    end
   end
   return result
  end)
  if opt.auto then
   local hit=cfg.hit or 0x40
   tap(mem,'w',(p+hit)&~3,(p+hit)|3,'Seibu native received contact bomb request',function(a,d,mask)
    if pc.value<cfg.collision_first or pc.value>cfg.collision_last then return end
    local shift=((p+hit)-a)*8
    local contact=(d>>shift)&0xffff
    if contact&(cfg.hit_mask or 0x100)==0 or not request(i) then return end
    pending[i].contact=contact
    local old=mem:read_u16(p+hit)
    return (d&~(0xffff<<shift))|(old<<shift)
   end)
   if cfg.hit then tap(mem,'w',p+4,p+7,'Viper native pending received interrupt',function(a,d,mask)
    if pending[i] and pc.value>=cfg.collision_first and pc.value<=cfg.collision_last then return d&~2 end
   end) end
  end
 end
elseif cfg.kind=='cop' then
 local dev=assert(manager.machine.devices[':raiden2cop']);cop={}
 for k=0,1 do
  cop[k]={pos=emu.item(dev.items['0/cop_collision_info['..k..'].pos']),min=emu.item(dev.items['0/cop_collision_info['..k..'].min']),max=emu.item(dev.items['0/cop_collision_info['..k..'].max'])}
 end
 cop.regs=emu.item(dev.items['0/cop_regs'])
 tap(mem,'r',0x580,0x581,'Raiden II native received collision',function(a,d)
  if not received[pc.value] then return end
  local i=side(cpu.state.BP.value);if not i then return end
  local other=cpu.state.BW.value
  if mem:read_u16(other+0x54)>0 then contacts[i]={other=other,player=cfg.players[i],pc=pc.value,own_dx=(cop[0].min:read(0)+cop[0].max:read(0))/2-mem:read_i16(cfg.players[i]+6),own_dy=(cop[0].min:read(1)+cop[0].max:read(1))/2-mem:read_i16(cfg.players[i]+0xa),other_dx=(cop[1].min:read(0)+cop[1].max:read(0))/2-mem:read_i16(other+6),other_dy=(cop[1].min:read(1)+cop[1].max:read(1))/2-mem:read_i16(other+0xa),own_width=cop[0].max:read(0)-cop[0].min:read(0),other_width=cop[1].max:read(0)-cop[1].min:read(0)} end
  local result=d
  if opt.small then
   result=result&~3
   for axis=0,1 do
    local lo=signed(cop[0].min:read(axis));local hi=signed(cop[0].max:read(axis));local radius=cfg.core_radius or (hi-lo)/6
    local centre=signed(cop[0].pos:read(axis));local other_lo=signed(cop[1].min:read(axis));local other_hi=signed(cop[1].max:read(axis))
    if centre+radius<=other_lo or centre-radius>=other_hi then result=result|(1<<axis) end
   end
   stats.small[i]=stats.small[i]+1
  end
  local p=cfg.players[i];local other=cpu.state.BW.value
  if result&3==0 and mem:read_u8(cfg.cop_bomb_busy or 0x9f68)==0 and (not cfg.cop_bomb_lock or mem:read_u16(cfg.cop_bomb_lock)==0) and mem:read_u16(p+0x54)>0 and mem:read_u16(other+0x54)>0 and request(i) then return result|3 end
  return result
 end)
elseif cfg.kind=='dualv30' then
 video_flip=emu.item(assert(manager.machine.devices[':'].items['0/m_flipscreen']))
 local sub=manager.machine.devices[':sub'];local sm=sub.spaces.program;native_memory=sm;local spc=sub.state.CURPC or sub.state.PC
 tap(sm,'r',0x428,0x1087,'Raiden native received body cells',function(a,d,mask)
  local node=sub.state.BP.value
  if node<0x428 or node>0x1076 or spc.value<0xfca50 or spc.value>=0xfcc10 then return end
  local i=side(sm:read_u16(node+4));if not i then return end
  local othernode=sub.state.BW.value;local other=sm:read_u16(othernode+4)
  if other>0 and other<0x7000 and sm:read_u16(othernode+6)>0 and mem:read_u8(other)~=0 then contacts[i]={other=other,player=cfg.players[i],pc=spc.value,own_dx=sm:read_i16(node)+sm:read_u16(node+0x10)/2-mem:read_i16(cfg.players[i]+2),own_dy=sm:read_i16(node+2)+sm:read_u16(node+0xe)/2-mem:read_i16(cfg.players[i]+4),other_dx=sm:read_i16(othernode)+sm:read_u16(othernode+0x10)/2-mem:read_i16(other+2),other_dy=sm:read_i16(othernode+2)+sm:read_u16(othernode+0xe)/2-mem:read_i16(other+4),own_width=sm:read_u16(node+0x10),other_width=sm:read_u16(othernode+0x10)} end
  if not opt.small then return end
  local off=a-node;local axis=off==0 or off==0x10
  if off~=0 and off~=2 and off~=0xe and off~=0x10 then return end
  local size=sm:read_u16(node+(axis and 0x10 or 0xe));local inset=size//3
  stats.small[i]=stats.small[i]+1
  local reduced=size-2*inset
  local shape=sm:read_u8(node+8);local offset=sm:read_i16(0xc0000+shape*8+(axis and 0 or 2))
  local origin=sm:read_i16(node+(axis and 0 or 2))-offset
  return (off<4 and math.floor(origin-reduced/2) or reduced)&0xffff
 end)
 if opt.auto then for i,p in ipairs(cfg.players) do
  local a=cfg.stock[i]-0x10+0x1a
  tap(mem,'r',a&~1,a|1,'Raiden native received contact bomb request',function(at,d,mask)
   if pc.value~=0xfc671 or cpu.state.BP.value~=p or mem:read_u8(p)==0 then return end
   local shift=(a-at)*8
   if (pending[i] or mem:read_u16(0x420)==0 and mem:read_u16(0x41e)==0 and mem:read_u16(0x4c04)==0 and mem:read_u8(p+0x57)==0) and (d>>shift)&0xffff==0 and request(i) then return d|(1<<shift) end
  end)
 end end
end
_G.stg_batch5={config=cfg,taps=taps,points=points,stats=stats,pending=pending,stock=stock,cop=cop,contacts=contacts,options=opt}
emu.register_frame_done(function()
 frame=frame+1;busy=true;local dxpts=dxbuf and dxpoints()
 for i,p in ipairs(cfg.players) do
  local q=pending[i]
  if q then
   if not q.accepted and stock(i)<q.stock then
    -- Extend protection only after native stock consumption; rejected input still expires in four frames.
    q.accepted=true;q.protect_until=cfg.bomb_protection_frames and frame+cfg.bomb_protection_frames or q.deadline
    stats.accepted[i]=stats.accepted[i]+1;buttons[i]:clear_value()
   end
   if q.accepted then
    if frame>=q.protect_until then pending[i]=nil end
   elseif frame>=q.deadline then
    stats.failed[i]=stats.failed[i]+1;pending[i]=nil;retry[i]=frame+30;buttons[i]:clear_value()
    -- Resume the original received-contact path when the native input is rejected.
    if cfg.kind=='spi' then
     local hit=cfg.hit or 0x40;mem:write_u16(p+hit,mem:read_u16(p+hit)|(q.contact or 0x100));mem:write_u16(p+4,mem:read_u16(p+4)|2)
    elseif cfg.kind=='cop' then
     mem:write_u16(p+0x54,0);mem:write_u16(mem:read_u16(p+0xe)+2,1)
     mem:write_u16(p+0x58,mem:read_u16(p+0x58)|0x20);mem:write_u16(p+0x7c,mem:read_u16(p+0x58));mem:write_u8(p+0x41,0)
     local a=p+(cfg.cop_action or 0x72);local action=mem:read_u16(a);mem:write_u16(a,0);if action~=0 then mem:write_u16(p+0x5c,action);mem:write_u16(p+0x6e,0) end
     mem:write_u16(p+0x3c,mem:read_u16(p+0x3c)|2)
    else
     mem:write_u16(p+0xc,0);mem:write_u16(p+0xa,0);mem:write_u8(p+0x10,(mem:read_u8(p+0x10)+1)&255);mem:write_u16(p+0x26,0xda8b)
    end
   end
  end
  points[i]=nil;local x,y,alive
  if cfg.kind=='spi' then
   alive=mem:read_u8(p+(cfg.actor or 0x4a))~=0 and mem:read_u8(p+(cfg.category or 0x4b))~=0
   x=(mem:read_i16(p+0x26)+mem:read_i16(p+0x2a))/2-mem:read_i16(cfg.scroll+2)
   y=(mem:read_i16(p+0x24)+mem:read_i16(p+0x28))/2-mem:read_i16(cfg.scroll)
  elseif cfg.kind=='cop' then
   alive=mem:read_u16(p+0x54)>0
   local scroll=cfg.scroll or 0x9d56;x=signed(mem:read_u16(p+0xa)-mem:read_u16(scroll+2));y=signed(mem:read_u16(p+6)-mem:read_u16(scroll))
   if dxpts then
    local pos=dxpts[i]
    alive=alive and pos~=nil
    if pos then x=pos[1];y=pos[2] end
   end
   if not opt.small then x=x-3.5 end
  else
   alive=mem:read_u8(p)~=0 and mem:read_u16(p+0xa)~=0
   x=mem:read_i16(p+4)-mem:read_i16(0x130e);y=mem:read_i16(p+2)-mem:read_i16(0x130c)
   if not opt.small then
    local cell=0xc0000+mem:read_u8(p+0xa)*8
    x=x+native_memory:read_i16(cell+2)+native_memory:read_u16(cell+6)/2
    y=y+native_memory:read_i16(cell)+native_memory:read_u16(cell+4)/2
   end
  end
  if video_flip and video_flip:read(0)~=0 then x=screen.width-1-x;y=screen.height-1-y end
  if alive and x>=0 and y>=0 and x<screen.width and y<screen.height then points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end end
 end
 busy=false
end)

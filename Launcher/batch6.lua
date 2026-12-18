-- Received-contact geometry and native defensive inputs for SNK/Seta games.
if _G.stg_batch6 then return end
local json=require('json');local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local function read(path) local f=assert(io.open(path,'rb'));local r=json.parse(f:read('*a'));f:close();return r end
local cfg=assert(read(folder..'/batch6.json')[emu.romname()]);local opt=read(assert(os.getenv('STG_OPTIONS')))
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC or cpu.state.PC
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local taps,points,pending,buttons,retry,contacts={},{},{},{},{},{};local busy=false;local frame=0
local stats={small={0,0},auto={0,0},accepted={0,0},failed={0,0}}
local flip_item=manager.machine.devices[':'].items['0/m_flip_screen_x'];local snk_flip=flip_item and emu.item(flip_item)
local function side(p) for i,b in ipairs(cfg.players) do if p==b then return i end end end
local function tap(kind,a,b,name,fn)
 local function call(at,d,mask) if busy then return end;busy=true;local r=fn(at,d,mask);busy=false;return r end
 taps[#taps+1]=kind=='r' and mem:install_read_tap(a,b,name,call) or mem:install_write_tap(a,b,name,call)
end
local function stock(i) return cfg.stock and mem:read_u16(cfg.stock[i]) or 0 end
if opt.auto and cfg.stock then for i=1,2 do
 for _,f in pairs(assert(manager.machine.ioport.ports[cfg.ports[i]]).fields) do if f.mask==cfg.buttons[i] then buttons[i]=f end end
 assert(buttons[i],'Native defensive input unavailable')
end end
local function request(i)
 if pending[i] then return true end
 if not opt.auto or not cfg.stock or stock(i)==0 or frame<(retry[i] or 0) then return false end
 if cfg.kind=='seta' and (mem:read_u16(0xffece2)~=0 or mem:read_u16(0xfffaae)~=0) then return false end
 pending[i]={stock=stock(i),deadline=frame+4};buttons[i]:set_value(1);stats.auto[i]=stats.auto[i]+1;return true
end
if opt.small and cfg.patches then for _,p in ipairs(cfg.patches) do
 if cfg.kind=='ssv' then assert(mem:read_u8(p[1])==p[2],'Unexpected SSV receive operand');mem:write_direct_u8(p[1],p[3])
 else assert(mem:read_u16(p[1])==p[2],'Unexpected Seta receive operand');mem:write_direct_u16(p[1],p[3]) end
end end
if cfg.kind=='snk' then
 local hurt={};for _,v in ipairs(cfg.hurt_returns) do hurt[v]=true end
 for i,p in ipairs(cfg.players) do
  tap('r',p+0x20,p+0x23,'SNK native player received radii',function(a,d)
   if pc.value<0x12c3a or pc.value>=0x12cfe or cpu.state.A1.value~=p or not hurt[mem:read_u32(cpu.state.SP.value+32)] then return end
   contacts[i]={other=cpu.state.A0.value,player=p,pc=pc.value}
   if opt.small then stats.small[i]=stats.small[i]+1;return d==0 and 0 or math.max(1,d//3) end
  end)
 end
elseif cfg.kind=='seta' then
 dofile(folder..'/twineagl_sprites.lua')(screen,mem,cpu,taps)
 for i,p in ipairs(cfg.players) do
  tap('r',p,p+5,'Twin Eagle received player coordinates',function(a,d)
   -- Both projectile formats meet at the same rendered fuselage core.
   local inset=cfg.read_insets[tostring(pc.value)];if not inset then return end
   contacts[i]={other=cpu.state.A0.value,player=p,pc=pc.value}
   if opt.small then stats.small[i]=stats.small[i]+1;return (d+inset)&0xffff end
  end)
  if opt.auto then tap('w',cfg.hit[i],cfg.hit[i]+1,'Twin Eagle native received hit',function(a,d)
   if d~=0xffff or pc.value<0xfcd8 or pc.value>0xfe64 then return end
   if request(i) then return 0 end
  end) end
 end
else
 for i,p in ipairs(cfg.players) do
  tap('r',(p+0xa)&~1,(p+0xf)|1,'Twin Eagle II received player coordinates',function(a,d,mask)
   if pc.value~=0xe19aea and pc.value~=0xe19b0a and pc.value~=0xe19bae and pc.value~=0xe19bce then return end
   contacts[i]={player=p,fp=cpu.state.FP.value,pc=pc.value}
   if opt.small then stats.small[i]=stats.small[i]+1;if pc.value==0xe19aea or pc.value==0xe19bae then
    local adjusted=(mem:read_u16(p+0xa)+cfg.body_x)&0xffff;local result=d
    for byte=0,1 do local shift=(p+0xa+byte-a)*8
     if shift>=0 and shift<16 and mask&(0xff<<shift)~=0 then result=(result&~(0xff<<shift))|(((adjusted>>(byte*8))&0xff)<<shift) end
    end
    return result
   end end
  end)
  if opt.auto then
   local inv=cfg.inv[i]
   tap('r',inv&~1,(inv+1)|1,'Twin Eagle II native received invulnerability check',function(a,d,mask)
    if pc.value~=0xe19b2b and pc.value~=0xe19bef or cpu.state.R6.value~=p then return end
    local shift=(inv-a)*8
    if shift>=0 and shift<16 and mem:read_u16(inv)==0 and request(i) then return d|(1<<shift) end
   end)
  end
 end
end
_G.stg_batch6={config=cfg,options=opt,taps=taps,points=points,pending=pending,contacts=contacts,stats=stats,stock=stock}
emu.register_frame_done(function()
 frame=frame+1;busy=true
 for i,p in ipairs(cfg.players) do
  local q=pending[i]
  if q then
   if not q.accepted and stock(i)<q.stock then q.accepted=true;q.until_frame=cfg.protection and frame+cfg.protection or q.deadline;stats.accepted[i]=stats.accepted[i]+1;buttons[i]:clear_value() end
   -- Twin Eagle's bomb travels first and then explodes. Keep this one defence
   -- until that native action finishes; subsequent contacts do not spend more B.
   local bomb_active=cfg.kind=='seta' and (mem:read_u16(0xffece2)~=0 or mem:read_u16(0xfffaae)~=0)
   if q.accepted then if frame>=q.until_frame and not bomb_active then pending[i]=nil end
   elseif frame>=q.deadline then
    pending[i]=nil;retry[i]=frame+30;buttons[i]:clear_value();stats.failed[i]=stats.failed[i]+1
    if cfg.kind=='seta' then mem:write_u16(cfg.hit[i],0xffff)
    else mem:write_u16(p+0x22,0);mem:write_u16(p+0x36,mem:read_u16(p+0x36)|0x20) end
   end
  end
  points[i]=nil;local x,y,alive
  if cfg.kind=='snk' then
   alive=mem:read_u16(p)>0 and mem:read_u16(p+0xc)&0xc==0
   x=mem:read_i16(p+6)+8;y=mem:read_i16(p+8)+8-16
   if snk_flip and snk_flip:read(0)~=0 then x=255-x;y=223-y end
  elseif cfg.kind=='seta' then
   alive=mem:read_u16(i==1 and 0xffe93a or 0xffe93c)~=0 and mem:read_u16(cfg.inv[i])~=0xffff and mem:read_u16(cfg.hit[i])==0
   local cx=mem:read_i16(p);local cy=mem:read_i16(p+4)-8
   local ox=mem:read_i16(0xffcdd2);local oy=mem:read_i16(0xffd62e)+mem:read_i16(0xffcdd4)
   -- Project the central fuselage tile through the native X1-001 offsets and screen flip.
   if mem:read_u16(0xd00600)&0x40~=0 then x=(-cx+ox-9)&511;y=(cy+oy+26)&255
   else x=(cx+ox+24)&511;y=(226-cy-oy)&255 end
  else
   alive=mem:read_u16(p+0x69)&4~=0 and mem:read_u16(p+0x22)>0
   local flip=mem:read_u16(0x1c0074);local sx=mem:read_i16(p+0xa)+(opt.small and cfg.body_x or 0)+mem:read_i16(0x1c004c)
   local sy=mem:read_i16(p+0xe)+mem:read_i16(0x1c004e);local offx=(flip&127)-(flip&128)
   local scroll=mem:read_u16(0x1c0070);local offy=-((scroll&511)-(scroll&512)+mem:read_u16(0x1c006a)+1)
   x=offx+(flip&0x1000~=0 and 256-sx or sx);y=offy+(flip&0x4000~=0 and sy or -sy)
  end
  if alive and x>=0 and y>=0 and x<screen.width and y<screen.height then points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end end
 end
 busy=false
end)

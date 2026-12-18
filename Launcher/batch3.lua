-- Native geometry and video ordering for the third STG batch.
if _G.stg_batch3 then return end
local json=require('json')
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local function read(path) local f=assert(io.open(path,'rb'));local v=json.parse(f:read('*a'));f:close();return v end
local cfg=assert(read(folder..'/batch3.json')[emu.romname()]);local opt=read(assert(os.getenv('STG_OPTIONS')))
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC or cpu.state.PC
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local taps,points={},{};local stats={small={0,0},video=0};local busy=false
local neo_strips={}
if cfg.kind=='neo' then
 taps[#taps+1]=mem:install_write_tap(0x3c0000,0x3c0001,'Native player screen projection',function(a,d)
  if busy or pc.value~=0xa5b8 then return end
  local owner=cpu.state.A5.value
  for i,p in ipairs(cfg.players) do if owner==p then neo_strips[i]=d&511 end end
 end)
end
-- Zed draws each player in a native 3-by-3 tile frame (48 by 48).
-- Centre the reduced body in that frame; independent dots still reflect the
-- native body when small hitboxes are disabled.
if cfg.kind=='neo' and opt.small then
 for _,p in ipairs(cfg.players) do
  taps[#taps+1]=mem:install_read_tap(p+0x40,p+0x43,'Zed reduced body centre',function(a,d)
   if busy then return end
   if a==p+0x40 and (pc.value==0x87d6 or pc.value==0x9346) then return (d-mem:read_i16(p+0x44)+24)&0xffff end
   if a==p+0x42 and (pc.value==0x87c0 or pc.value==0x9330) then return (d-mem:read_i16(p+0x46)+24)&0xffff end
  end)
 end
end
local function narrow(v) return v==0 and 0 or math.max(1,v-2*(v//3)) end
local function tap(first,last,name,fn) taps[#taps+1]=mem:install_read_tap(first,last,name,fn) end
if cfg.kind=='nmk' or cfg.kind=='neo' then
 local pcs={};for _,v in ipairs(cfg.body_pcs) do pcs[v]=true end
 if opt.small then for i,p in ipairs(cfg.players) do
  tap(p+0x48,p+0x4b,'Native player body radii',function(a,d,mask)
   if busy or not pcs[pc.value] then return end
   stats.small[i]=stats.small[i]+1;return narrow(d)
  end)
 end end
elseif cfg.kind=='deco' and opt.small then
 local pcs={};for _,v in ipairs(cfg.body_pcs) do pcs[v]=true end
 -- These are the native received-contact envelopes, separate from weapon and pickup tests.
 tap(0xff8000,0xffbfff,'Double Wings received contact envelope',function(a,d,mask)
  if busy or not pcs[pc.value] then return end
  local owner=(pc.value==0xe894 or pc.value==0xe8aa or pc.value==0xed2a or pc.value==0xed40) and 1 or 2
  stats.small[owner]=stats.small[owner]+1;return narrow(d)
 end)
elseif cfg.kind=='aero' then
 -- Scratchpad stores the real player entity pointers; entity +30 selects its
 -- native received-body table. The 8-byte cells are Y, height, X, width.
 if opt.small then
  tap(0x80120000,0x8013ffff,'Aero Fighters Special native body cells',function(a,d,mask)
   if busy or pc.value<0x80044700 or pc.value>=0x80045000 then return end
   busy=true;local result=d
   for i,p in ipairs(cfg.players) do
    local b=mem:read_u32(p)
    if b>=0x80000000 and b<0x80200000 then
     local first=mem:read_u32(b+0x30);local count=mem:read_u8(b+0x72)
     if count>0 and a+3>=first and a<first+count*8 then
      for shift=0,16,16 do
       local address=a+shift//8
       if address>=first and address<first+count*8 and mask&(0xffff<<shift)~=0 then
        local offset=(address-first)%8;local v=(d>>shift)&0xffff
        if offset%4==2 then v=narrow(v)
        else v=(v+mem:read_u16(address+2)//3)&0xffff end
        result=(result&~(0xffff<<shift))|(v<<shift)
       end
      end
      stats.small[i]=stats.small[i]+1
     end
    end
   end
   busy=false;return result~=d and result or nil
  end)
 end
end
local patched=false
local function patch_constants()
 if patched or not opt.small or not cfg.patches then return end
 for _,p in ipairs(cfg.patches) do
  assert(mem:read_u8(p[1])==p[2],string.format('Unexpected native geometry operand %X',p[1]))
  mem:write_direct_u8(p[1],p[3])
 end
 patched=true;stats.constants=true
end
if cfg.kind=='argus' and opt.small then
 local pcs={};for _,v in ipairs(cfg.y_pcs) do pcs[v]=true end
 tap(0xf200,0xf7ff,'Argus native body origin inset',function(a,d,mask)
  if busy or not pcs[pc.value] then return end
  busy=true;local p=mem:read_u16(0xe0e0);local large=mem:read_u8(0xe004)&0x40~=0;busy=false
  if a==p+12 then stats.small[1]=stats.small[1]+1;return (d+(large and 10 or 5))&255 end
 end)
end
_G.stg_batch3={config=cfg,taps=taps,stats=stats,points=points,neo_strips=neo_strips}
dofile(folder..'/native_defence.lua')(cfg,mem,cpu,opt,stats,taps)
if cfg.kind=='aero' then dofile(folder..'/aero_sprites.lua')(cfg,mem,cpu,stats,taps) end
-- Restore temporary video records before sampling native coordinates for the dot.
if cfg.kind~='aero' then dofile(folder..'/batch3_sprites.lua')(cfg,screen,mem,cpu,stats,taps) end
emu.register_frame_done(function()
 busy=true
 -- All three Z80 games have finished their native startup checks before play.
 if not patched and cfg.patches then
  local active=cfg.kind=='argus' and mem:read_u8(0xe000)&0x80~=0 or cfg.kind=='valtric' and mem:read_u8(0xe000)&0x80~=0 or cfg.kind=='turtle' and mem:read_u8(0xc080)~=0
  if active then patch_constants() end
 end
 for i,p in ipairs(cfg.players) do
  points[i]=nil;local x,y,alive
  if cfg.kind=='nmk' or cfg.kind=='neo' then
   alive=mem:read_u16(p)~=0 and mem:read_u16(p+0x3c)==0 and mem:read_u16(p+0x28)>0
   x=mem:read_u16(p+0x40)&511;y=mem:read_u16(p+0x42)&511
   if cfg.kind=='nmk' then x=x+(cfg.hires and 64 or 0);y=y-16
   else
    local slot=neo_strips[i]
    if slot then
     local vram=emu.item(manager.machine.devices[':spritegen'].items['0/m_videoram'])
     -- ARCADE exposes a 288-pixel cropped view; MAME exposes all 320.
     local crop_x=(320-screen.width)/2
     x=(((vram:read(0x8400+slot)>>7)+(opt.small and 24 or mem:read_i16(p+0x44)))&511)-crop_x
     y=((512-(vram:read(0x8200+slot)>>7)+(opt.small and 24 or mem:read_i16(p+0x46)))&511)-16
    else alive=false end
   end
  elseif cfg.kind=='deco' then
   local state=cfg.players[1]+0x3800+(i-1)*0xc0
   alive=mem:read_u16(state+0x24)==0 and mem:read_u16(state+0x22)==0 and mem:read_u8(state+0x9d)>0
   local flipped=mem:read_u16(0x28c000)&0x80~=0
   x=flipped and mem:read_i16(p)+2 or 318-mem:read_i16(p)
   y=flipped and mem:read_i16(p+4)-8 or 248-mem:read_i16(p+4)
  elseif cfg.kind=='argus' then
   local b=mem:read_u16(0xe0e0);alive=mem:read_u8(0xe000)&0x80~=0 and mem:read_u8(0xe004)&0x81==0
   x=mem:read_u8(b+12)+7.5;y=128-16
  elseif cfg.kind=='valtric' then
   alive=mem:read_u8(0xe000)&0x80~=0 and mem:read_u8(0xe090)&0x0f==0
   -- Both native collision operands use tile origins; the common 8-pixel
   -- projection offset is also present on incoming projectiles.
   local offset=mem:read_u8(0xe092)~=0 and 16 or 8
   x=mem:read_u8(0xf4dc)+offset;y=mem:read_u8(0xf4db)+offset-16
  elseif cfg.kind=='turtle' then
   alive=mem:read_u8(p)~=0 and mem:read_u8(p+0x1d)&0x80==0
   x=mem:read_u8(p+0x63)+((mem:read_u8(p+0x61)&0x10)~=0 and 256 or 0)-64;y=mem:read_u8(p+0x62)-16
  elseif cfg.kind=='aero' then
   local b=mem:read_u32(p)
   if b>=0x80000000 and b<0x80200000 then
    alive=mem:read_u32(b+0x6c)&0x29==0 and mem:read_u8(b+0x72)>0
    local r=mem:read_u32(b+0x30)
    -- The native PSX projection exchanges the two logical collision axes.
    x=mem:read_i16(b+0x4e)+mem:read_i16(r)+mem:read_u16(r+2)/2+161
    y=mem:read_i16(b+0x4c)+mem:read_i16(r+4)+mem:read_u16(r+6)/2+120
   end
  end
  if alive and x and x>=0 and y>=0 and x<screen.width and y<screen.height then
   points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end
  end
 end
 busy=false
end)

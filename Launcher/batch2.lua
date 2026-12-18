if _G.stg_batch2 then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local json=require('json')
local function read(path) local f=assert(io.open(path,'rb'));local v=json.parse(f:read('*a'));f:close();return v end
local cfg=assert(read(folder..'/batch2.json')[emu.romname()])
local opt=read(assert(os.getenv('STG_OPTIONS')))
local cpu=manager.machine.devices[cfg.cpu or ':maincpu'] or manager.machine.devices[':maincpu'];local mem=cpu.spaces.program
local pc=cpu.state.CURPC or cpu.state.PC
local screen;for _,s in pairs(manager.machine.screens) do screen=s;break end
local draw=dofile(folder..'/hitpoint_style.lua')
local taps={};local reading=false;local points={};local stats={small={0,0},video=0}
local function narrowed(v) return math.max(1,v//3) end
local function patch_collision()
 for _,patch in ipairs(cfg.patches or {}) do
  assert(mem:read_u16(patch.address)==patch.before,'Unsupported native player collision code')
  mem:write_direct_u16(patch.address,patch.after)
 end
end
if cfg.kind=='edf' and opt.small then
 local values={[0]=7,[2]=1,[4]=0xfffe,[6]=0}
 local allowed={};for _,v in ipairs({0xab5c,0xab60,0xab68,0xab6a,0xab72,0xab74,0xab84,0xab88,0xab90,0xab94,0xab9e,0xaba2}) do allowed[v]=true end
 taps[#taps+1]=mem:install_read_tap(0xabe6,0xabed,'EDF centered native player rectangle',function(a,d)
  if reading or not allowed[pc.value] then return end
  for i,p in ipairs(cfg.players) do if cpu.state.A0.value==p.base or cpu.state.A1.value==p.base then stats.small[i]=stats.small[i]+1 end end
  return values[a-0xabe6]
 end)
end
if cfg.kind=='airbustr' and opt.small then
 local allowed={};for _,v in ipairs({0x1213,0x121e,0x122d,0x1238,0x12c2,0x12cd,0x12dc,0x12e7,0x1344,0x134f,0x135e,0x1369,0x1391,0x139c,0x13ab,0x13b6}) do allowed[v]=true end
 for i,p in ipairs(cfg.players) do for bank=0xd9,0xdc do
  local address=bank*256+(p.base&255)
  taps[#taps+1]=mem:install_read_tap(address,address,'Air Buster centered native player rectangle',function(a,d)
   if reading or not allowed[pc.value] then return end
   stats.small[i]=stats.small[i]+1
   return bank==0xd9 and d+3 or bank==0xdb and d+1 or 2
  end)
 end end
end
if opt.small then
 if cfg.kind=='nemesis' then
  local applied=false
  taps[#taps+1]=mem:install_read_tap(0x60800,0x60801,'Nemesis native collision entry',function()
   if not reading and not applied and pc.value==0xf8f6 then patch_collision();applied=true;stats.small[1]=stats.small[1]+1 end
  end)
 else patch_collision() end
end
if cfg.body and opt.small then
 local allowed={};for _,v in ipairs(cfg.body.pcs) do allowed[v]=true end
 for i,p in ipairs(cfg.players) do
  local first=p.base+cfg.body.first;local last=p.base+cfg.body.last
  if cfg.body.little or cfg.body.big32 then first=first&~3;last=last|3 end
  taps[#taps+1]=mem:install_read_tap(first,last,'Native player dimensions',function(a,d,mask)
   if reading or not allowed[pc.value] then return end
   if cfg.body.big32 then
    local result=d
    for shift=0,16,16 do
     local offset=a+(shift==16 and 0 or 2)-p.base
     if offset>=cfg.body.first and offset<=cfg.body.last and mask&(0xffff<<shift)~=0 then result=(result&~(0xffff<<shift))|(narrowed((d>>shift)&0xffff)<<shift) end
    end
    stats.small[i]=stats.small[i]+1;return result
   end
   if cfg.body.little then
    reading=true
    if cfg.kind=='gametngk' and pc.value>=0xffe06e00 and mem:read_u16(cpu.state.R19.value)&0x2000~=0 then reading=false;return end
    local result=d
    for j=0,3 do
     local address=a+j;local offset=address-p.base-cfg.body.first
     if offset>=0 and offset<=cfg.body.last-cfg.body.first and mask&(0xff<<(8*j))~=0 then
      local field=p.base+cfg.body.first+(offset//2)*2
      local v=mem:read_u16(field)
      if cfg.kind=='gametngk' then
       local pair=p.base+cfg.body.first+(offset//4)*4
       local width=mem:read_i16(pair+2);local inset=math.abs(width)//3
       v=(v+(offset%4<2 and -inset or 2*inset))&0xffff
      else v=narrowed(v) end
      result=(result&~(0xff<<(8*j)))|(((v>>(8*(offset%2)))&0xff)<<(8*j))
     end
    end
    reading=false;stats.small[i]=stats.small[i]+1;return result
   end
   stats.small[i]=stats.small[i]+1
   if cfg.body.bytes then
    local result=d
    for shift=0,8,8 do if mask&(0xff<<shift)~=0 then result=(result&~(0xff<<shift))|(narrowed((d>>shift)&0xff)<<shift) end end
    return result
   end
   if cfg.kind=='vulcan' or cfg.kind=='xexex' then return d-2*(d//3) end
   return narrowed(d)
  end)
  if cfg.kind=='vulcan' then
   taps[#taps+1]=mem:install_read_tap(p.base+0x1c,p.base+0x1f,'Native inset rectangle origin',function(a,d,mask)
    if reading or pc.value~=0x6dfc and pc.value~=0x6e02 and pc.value~=0x6e14 and pc.value~=0x6e1a then return end
    reading=true;local inset=mem:read_u16(p.base+0x14+(a-p.base-0x1c))//3;reading=false
    return (d+inset)&0xffff
   end)
  end
  if cfg.kind=='xexex' then
   taps[#taps+1]=mem:install_read_tap(p.base+0x26,p.base+0x29,'Xexex centered native rectangle',function(a,d,mask)
    if reading or pc.value~=0x8c7c and pc.value~=0x8c82 and pc.value~=0x8c96 and pc.value~=0x8c9c then return end
    reading=true;local inset=mem:read_u16(p.base+0x1e+(a-p.base-0x26))//3;reading=false
    return (d+inset)&0xffff
   end)
  end
 end
end
if cfg.kind=='twinbee' and opt.small then
 for i,p in ipairs(cfg.players) do
  taps[#taps+1]=mem:install_read_tap(p.base+0x24,p.base+0x25,'TwinBee native body radii',function(a,d,mask)
   if reading or pc.value~=0x4ed0 and pc.value~=0x4ee8 and pc.value~=0x4f6e and pc.value~=0x4f7e then return end
   stats.small[i]=stats.small[i]+1
   -- Each axis occupies a byte of one 68000 word. Touch only the byte read by the CPU.
   local result=d
   for shift=0,8,8 do if mask&(0xff<<shift)~=0 then result=(result&~(0xff<<shift))|(narrowed((d>>shift)&0xff)<<shift) end end
   return result
  end)
 end
elseif cfg.kind=='thndrx2' and opt.small then
 taps[#taps+1]=mem:install_read_tap(0x99aa,0xa1ff,'Thunder Cross II native body table',function(a,d,mask)
  if reading then return end
  local current=pc.value;local base
  if current==0x9852 or current==0x985a then base=cpu.state.A5.value
  elseif current==0x989e or current==0x98b8 then base=cpu.state.A0.value
  else return end
  for i,p in ipairs(cfg.players) do if base==p.base then stats.small[i]=stats.small[i]+1;return narrowed(d) end end
 end)
end
local latched={}
if cfg.kind=='thndrx2' then
 local owners={};local order={}
 taps[#taps+1]=mem:install_write_tap(0x700400,0x7007ff,'Thunder Cross II sprite ownership',function(a,d,mask)
  if a%8~=0 or mask&0xff00==0 then return end
  local slot=(a-0x700400)//8
  if pc.value==0x531a then
   local base=cpu.state.A5.value-0x20
   owners[slot]=base==cfg.players[1].base or base==cfg.players[2].base
  elseif pc.value==0x5358 then
   -- The native renderer has finished the list and now assigns its order bytes.
   if d&0x7f00==0 then
    local entries={};for s=0,slot do entries[#entries+1]={slot=s,player=owners[s],native=slot-s} end
    table.sort(entries,function(x,y) if not not x.player~=not not y.player then return not not x.player end;return x.native<y.native end)
    for rank,e in ipairs(entries) do order[e.slot]=rank-1 end
   end
   stats.video=stats.video+1
   return (d&0xff)|((0x80|order[slot])<<8)
  end
 end)
end
if cfg.kind=='vulcan' then
 local p=cfg.players[1]
 taps[#taps+1]=mem:install_write_tap(p.base+0x1e,p.base+0x1f,'Vulcan native body projection',function(a,d,mask)
  if pc.value~=0x6a6c then return end
  reading=true
  latched[1]={x=mem:read_i16(p.base+0x1c)+mem:read_u16(p.base+0x14)/2,y=240-d-mem:read_u16(p.base+0x16)/2}
  reading=false
 end)
end
if cfg.kind=='twinbee' then
 -- K053244 exposes ROM data when read, so obtain the initial offsets from the
 -- game's own initialization operands and track subsequent register writes.
 local regs={mem:read_u8(0xd1),mem:read_u8(0xd9),mem:read_u8(0xe1),mem:read_u8(0xe9)}
 local flipped=mem:read_u8(0x20402d)&8~=0
 if flipped then regs[2]=mem:read_u8(0x249);regs[3]=mem:read_u8(0x251) end
 regs[6]=flipped and 3 or 0
 local original={}
 do
  -- Restore the CPU-visible graphics words immediately after the hardware latch.
  -- Only the renderer's copied order changes; collision and actor RAM stay native.
  taps[#taps+1]=mem:install_write_tap(0x183a00,0x183a01,'TwinBee restore native sprite order',function()
   for a,v in pairs(original) do mem:write_u16(a,v) end;original={}
  end)
 end
 taps[#taps+1]=mem:install_write_tap(0x680000,0x68000b,'TwinBee video offsets',function(a,d,mask)
  local pair=(a-0x680000)//4*2
  if mask&0xff00~=0 then regs[pair+1]=(d>>8)&0xff end
  if mask&0xff~=0 then regs[pair+2]=d&0xff end
 end)
 taps[#taps+1]=mem:install_write_tap(0x68000c,0x68000d,'TwinBee video latch',function()
  reading=true
  for i,p in ipairs(cfg.players) do
   latched[i]={sx=mem:read_u16(p.base+0x0c),sy=mem:read_u16(p.base+8),ox=regs[1]*256+regs[2],oy=regs[3]*256+regs[4],flip=regs[6]}
  end
  do
   local entries={};local used={}
   for b=0x300000,0x303f80,0x80 do
    local attr=mem:read_u16(b);local order=attr&0x7f
    if attr&0x8000~=0 then
     original[b]=attr
     if used[order] then mem:write_u16(b,attr&0x7fff)
     else
      used[order]=true;local player=false
      for _,p in ipairs(cfg.players) do if b>=p.base and b<=p.base+0x100 then player=true end end
      entries[#entries+1]={base=b,attr=attr,order=order,player=player}
     end
    end
   end
   table.sort(entries,function(x,y) if x.player~=y.player then return x.player end;return x.order<y.order end)
   for rank,e in ipairs(entries) do mem:write_u16(e.base,(e.attr&0xff80)|(rank-1));stats.video=stats.video+1 end
  end
  reading=false
 end)
end
_G.stg_batch2={config=cfg,taps=taps,stats=stats,points=points}
emu.register_frame_done(function()
 reading=true
 for i,p in ipairs(cfg.players) do
  points[i]=nil
  local x,y,alive
  if cfg.kind=='twinbee' then
   alive=mem:read_u8(p.base+0x20)&0x80~=0 and mem:read_u16(p.base+0x2a)~=0
   if alive and latched[i] then
    -- These are the very same latched coordinates and global chip offsets used by K053245.
    -- Convert the body's logical collision offset through the renderer's axis directions.
    local sprite=latched[i]
    local fx=sprite.flip&1~=0;local fy=sprite.flip&2~=0
    x=sprite.sx+sprite.ox-96
    if fx then x=320-x end
    x=(x+93+(fx and 1 or -1)*mem:read_i16(p.base+0x26))&0x3ff
    if x>=768 then x=x-1024 end
    y=(-(sprite.sy*(fy and -1 or 1)+sprite.oy+7)+(fy and 1 or -1)*mem:read_i16(p.base+0x28))&0x3ff
    if y>=640 then y=y-1024 end
    y=y-16
   end
  elseif cfg.kind=='thndrx2' then
   alive=mem:read_u8(0x100e00)==2 and mem:read_u16(p.base)~=0 and mem:read_u8(p.base+2)==3 and mem:read_u8(p.base+0x11)~=0
   if alive then
    local r=0x99aa+mem:read_u8(p.base+0x11)*8
    x=(mem:read_i16(p.base+0x1c)+mem:read_i16(r))/8-112
    y=256-(mem:read_i16(p.base+0x1e)+mem:read_i16(r+4))/128
   end
  elseif cfg.kind=='salamand' then
   alive=mem:read_u8(p.base+1)==2 and mem:read_u8(p.base)&0x20==0
   x=mem:read_u16(p.base+6);y=240-mem:read_u16(p.base+10)
  elseif cfg.kind=='gradius3' then
   alive=mem:read_u8(p.base)&0x80~=0 and mem:read_u8(p.base+1)==3
   x=(mem:read_u32(p.base+8)-mem:read_u32(0x1038de))/256+mem:read_i16(p.base+0x36)
   y=240-mem:read_u32(p.base+12)/256-mem:read_i16(p.base+0x38)
  elseif cfg.kind=='vulcan' then
   alive=latched[i]~=nil
   if alive then x=latched[i].x;y=latched[i].y end
   latched[i]=nil
  elseif cfg.kind=='gametngk' then
   alive=mem:read_u8(p.base)==i
   x=mem:read_u16(p.base+0x0d)+mem:read_i16(p.base+0x48)+mem:read_i16(p.base+0x4a)/2
   y=mem:read_u16(p.base+5)-mem:read_u16(0xfee0044b)+mem:read_i16(p.base+0x44)+mem:read_i16(p.base+0x46)/2
  elseif cfg.kind=='p47aces' then
   alive=mem:read_u8(p.base)==4 and mem:read_u16(p.base+0x3a)==0
   x=mem:read_u16(p.base+0x50)-0x800
   y=mem:read_u16(p.base+0x52)-0x800
  elseif cfg.kind=='thunderx' then
   alive=mem:read_u8(p.base)&0x80~=0 and mem:read_u8(p.base+4)==2
   x=2*mem:read_u8(p.base+0xa)-96;y=240-2*mem:read_u8(p.base+0xb)
  elseif cfg.kind=='parodius' then
   alive=mem:read_u8(p.base+0x10)~=0 and mem:read_u8(p.base+0x11)==1
   x=mem:read_u16(p.base+2)-16;y=mem:read_u16(p.base+5)-16
  elseif cfg.kind=='xexex' then
   alive=mem:read_u8(p.base+2)&0x80~=0 and mem:read_u16(0x8224c+(i-1)*0x400)>0
   x=mem:read_u16(p.base+0xc)-mem:read_u16(0x82026)+mem:read_i16(p.base+0x1a)+mem:read_u16(p.base+0x1e)/2
   y=256-(mem:read_u16(p.base+8)-mem:read_u16(0x8202a)+mem:read_i16(p.base+0x1c)+mem:read_u16(p.base+0x20)/2)
  elseif cfg.kind=='gxclassic' then
   alive=mem:read_u16(p.base+0x30)~=0 and mem:read_u16(p.base+0x32)~=0 and mem:read_u16(p.base+0x4a)==0
   x=mem:read_i16(p.base+4);y=mem:read_i16(p.base+8)-16
  elseif cfg.kind=='salmndr2' then
   local state=mem:read_u8(p.base+2)
   alive=state>=2 and state<=5 and mem:read_i8(p.base)>=0 and mem:read_u8(p.base+1)>0
   x=mem:read_i32(p.base+0xae)/65536+mem:read_i16(p.base+6)-28
   y=240-mem:read_i32(p.base+0xb2)/65536-mem:read_i16(p.base+8)
  elseif cfg.kind=='nemesis' then
   alive=mem:read_u8(p.base)==1
   x=mem:read_u16(p.base+4)/256+(opt.small and 18 or 10);y=mem:read_u16(p.base+8)/256-8
  elseif cfg.kind=='p47' then
   local flag=mem:read_u16(i==1 and 0xf0028 or 0xf002e)
   alive=flag&0x1f~=0 and mem:read_u16(p.base+0xe)&0x4000==0
   x=(mem:read_u16(p.base+0xa)+19)&0x1ff;y=(mem:read_u16(p.base+0xc)&0x1ff)+9-16
  elseif cfg.kind=='edf' then
   alive=mem:read_u16(i==1 and 0x616f4 or 0x61954)>0 and mem:read_u16(p.base)&0x8000~=0
   x=mem:read_i16(p.base+0xa)+1.5;y=mem:read_i16(p.base+0xc)+0.5-16
  elseif cfg.kind=='airbustr' then
   alive=mem:read_u8(i==1 and 0xe663 or 0xe677)==5 and mem:read_u8(p.base+0x300)&3==0
   x=mem:read_u8(p.base+0x400)+16;y=mem:read_u8(p.base+0x500)-8
  end
  if alive and x and x>=0 and y>=0 and x<screen.width and y<screen.height then
   if opt.dot then draw(screen,x,y,i-1);points[i]={x=x,y=y} end
  end
 end
 reading=false
end)
dofile(folder..'/sprite_order.lua')(cfg,screen,mem,cpu,stats,taps)
dofile(folder..'/native_defence.lua')(cfg,mem,cpu,opt,stats,taps)

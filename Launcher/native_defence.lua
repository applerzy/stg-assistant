-- Native bomb input handoff for the recent game batches. No stock is created.
return function(cfg,mem,cpu,opt,stats,taps)
 if not opt.auto then return end
 local game=emu.romname();local pc=cpu.state.CURPC or cpu.state.PC
 local frame=0;local busy=false;local pending={};local buttons={};local extra_buttons={};local button_ports={};local retry_after={0,0}
 stats.auto={0,0};stats.accepted={0,0};stats.covered={0,0};stats.failed={0,0}
 if not cfg.auto_defence then return end
 for side=1,#cfg.players do
  local tag=(game=='aerofgts' or game=='turtship' or game=='parodius' or game=='valtric') and ':P'..side or game=='zedblade' and ':edge:joy:JOY'..side or (cfg.kind=='nmk' and ':IN1' or ':INPUTS')
  local mask=(game=='turtship' or game=='parodius') and 64 or (game=='fantjour' or game=='sexyparo') and (side==1 and 0x20000000 or 0x200000) or ((game=='aerofgts' or game=='zedblade' or side==1) and 32 or 8192)
  button_ports[side]={port=manager.machine.ioport.ports[tag],mask=mask}
  for _,f in pairs(manager.machine.ioport.ports[tag].fields) do
   if f.mask==mask then buttons[side]=f end
   if (game=='parodius' or game=='fantjour' or game=='sexyparo') and f.mask==mask//2 then extra_buttons[side]=f end
  end
  assert(buttons[side],'Native bomb button is unavailable')
 end
 if game=='valtric' then
  -- Alternating players share one body. Only the current player's input is polled.
  for _,f in pairs(manager.machine.ioport.ports[':P2'].fields) do if f.mask==32 then extra_buttons[1]=f end end
 end
 local function base(i) local p=cfg.players[i];return type(p)=='table' and p.base or p end
 local function distance(a,b) local v=(a-b)&0xffff;return math.abs(v>=0x8000 and v-0x10000 or v) end
 local function stock(i)
  local p=base(i)
  if game=='p47aces' then return mem:read_u8(p+0x42)
  elseif game=='gametngk' then return mem:read_u16(p+0x40)
  elseif game=='dblewing' then return mem:read_u8(base(1)+0x389f+(i-1)*0xc0)
  elseif game=='aerofgts' then return mem:read_u8(p+0x61)
  elseif game=='turtship' then return mem:read_u8(p+5)>>5
  elseif game=='valtric' then return mem:read_u8(0xe136)
  elseif game=='parodius' then return mem:read_u8(0x18ac)==0x89 and mem:read_u8(0x18ad) or 0
  elseif game=='fantjour' then return mem:read_u16(p+0x6e)==13 and mem:read_u16(p+0x70) or 0
  elseif game=='sexyparo' then return mem:read_u16(p+0xdc)==9 and mem:read_u16(p+0xda) or 0
  else return mem:read_u16(p+0x2e) end
 end
 local function request(i,ready)
  if pending[i] then return true end
  if frame<retry_after[i] or not ready or stock(i)==0 then return false end
  local fields={buttons[i]};if extra_buttons[i] then fields[#fields+1]=extra_buttons[i] end
  if game=='parodius' and mem:read_u8(0x1863)&8~=0 then
   fields={};for _,f in pairs(manager.machine.ioport.ports[':P2'].fields) do if f.mask==32 or f.mask==64 then fields[#fields+1]=f end end
  end
  pending[i]={stock=stock(i),deadline=frame+3,buttons=fields}
  stats.auto[i]=stats.auto[i]+1;for _,f in ipairs(fields) do f:set_value(1) end
  return true
 end
 local function readtap(first,last,name,fn)
  local tap=mem:install_read_tap(first,last,name,function(a,d,mask)
   if busy then return end;busy=true;local result=fn(a,d,mask);busy=false;return result
  end)
  taps[#taps+1]=tap;return tap
 end
 if cfg.kind=='nmk' or cfg.kind=='neo' then
  local entries=({hachamf={[0x9bcc]=0x40,[0x9c5a]=0x40,[0xaf96]=0x40,[0xb05c]=0x40},tdragon={[0xae34]=0x40,[0xb488]=0x40},tdragon2={[0x9054]=0x30,[0x9c22]=0x40},zedblade={[0x87ae]=0x40,[0x931c]=0x40}})[game]
  local function radius(v) return opt.small and (v==0 and 0 or math.max(1,v-2*(v//3))) or v end
  for i=1,2 do local p=base(i)
   readtap(p+0x3c,p+0x3d,'Native bomb before received contact',function(a,d)
    local pos=entries[pc.value]
    if not pos or cpu.state.A5.value~=p or d~=0 then return end
    local inv=mem:read_u16(p+0x2c)
    if game=='hachamf' then inv=inv|mem:read_u16(p+0x1a)
    elseif game=='tdragon' then inv=inv|mem:read_u16(p+0x1e)
    else inv=inv|mem:read_u16(p+0x3e) end
    if inv~=0 then return end
    local b=cpu.state.A6.value;local size=cpu.state.D0.value
    local dx=distance(mem:read_u16(b+pos),mem:read_u16(p+0x40))
    local dy=distance(mem:read_u16(b+pos+2),mem:read_u16(p+0x42))
    if dx>=radius(mem:read_u16(p+0x48))+((size>>16)&0xffff) or dy>=radius(mem:read_u16(p+0x4a))+(size&0xffff) then return end
    if request(i,true) then return 1 end
   end)
  end
 elseif game=='p47aces' then
  for i=1,2 do local p=base(i)
   readtap(p+0x34,p+0x37,'P-47 Aces native bomb handoff',function(a,d,mask)
    if pc.value~=0xffe10f8b or cpu.state.R10.value~=p or d&mask~=0 then return end
    if request(i,mem:read_u16(p+0x1e)==0 and mem:read_u8(0xfee0f843)==0 and mem:read_u8(0xfee0f8c3)==0) then return d|1 end
   end)
  end
 elseif game=='gametngk' then
  for i=1,2 do local p=base(i)
   readtap((p+0x42)&~3,(p+0x43)|3,'Game Paradise native bomb handoff',function(a,d,mask)
    if pc.value~=0xffe064c5 and pc.value~=0xffe07179 or cpu.state.R16.value~=p then return end
    local shift=((p+0x42)-a)*8
    if ((d>>shift)&0xffff)~=0 then return end
    if request(i,mem:read_u8(p)==i and mem:read_u16(p+0x74)==0 and mem:read_u8(0xfee0046a)<128) then return d|(1<<shift) end
   end)
  end
 elseif game=='dblewing' then
  for i=1,2 do local p=base(1)+0x3800+(i-1)*0xc0;local coords=base(i)
   readtap(p+0x20,p+0x23,'Double Wings native bomb before contact',function(a,d)
    local v=pc.value
    if d~=0 or mem:read_u32(p+0x20)~=0 or v~=(i==1 and 0xed14 or 0xed7a) and v~=(i==1 and 0xe87e or 0xe8e4) then return end
    local b=cpu.state.A1.value
    local function narrow(v) return opt.small and (v==0 and 0 or math.max(1,v-2*(v//3))) or v end
    if distance(mem:read_u16(coords)+2,mem:read_u16(b))>=narrow(mem:read_u16(b+0x10)) or distance(mem:read_u16(coords+4),mem:read_u16(b+4))>=narrow(mem:read_u16(b+0x12)) then return end
    if request(i,mem:read_u16(p+0x24)==0 and mem:read_u16(base(1)+0x228a)==0) then return 1 end
   end)
  end
 elseif game=='parodius' then
  readtap(0x18b1,0x18b1,'Parodius native blue bell before damage',function(a,d)
   if pc.value==0x6282 and d==0 and mem:read_u8(0x18b5)==0 and mem:read_u8(base(1)+0x11)==1 and request(1,mem:read_u8(0x370)==0 and mem:read_u8(0x3b8)==0) then return 1 end
  end)
  readtap(0x18ac,0x18ac,'Reserve Parodius blue bell for defence',function(a,d)
   local port=manager.machine.ioport.ports[mem:read_u8(0x1863)&8~=0 and ':P2' or ':P1']
   if pc.value==0x61d8 and d==0x89 and not pending[1] and port:read()&64~=0 then return 0 end
  end)
 elseif game=='fantjour' or game=='sexyparo' then
  local fant=game=='fantjour'
  for i=1,2 do local p=base(i);local inv=p+(fant and 0x34 or 0x4a);local kind=p+(fant and 0x6e or 0xdc)
   readtap(inv&~3,inv|3,'Native blue bell before received damage',function(a,d,mask)
    if pc.value~=(fant and 0x2b11c6 or 0x29d184) or (fant and cpu.state.A2.value or cpu.state.A1.value)~=p then return end
    local shift=(a==inv and 16 or 0)
    if (d>>shift)&0xffff~=0 then return end
    local ready=mem:read_u16(p+(fant and 0x72 or 0x6e))==0 and mem:read_u16(p+0x530)==0 and mem:read_u16(p+0x630)==0 and (not fant or mem:read_u16(p+0x96)==0)
    if request(i,ready) then return d|(1<<shift) end
   end)
   readtap(kind&~3,kind|3,'Reserve native blue bell for defence',function(a,d,mask)
    if pc.value~=(fant and 0x2b0c2e or 0x29ce3e) or pending[i] or stock(i)==0 then return end
    local port=button_ports[i]
    if port.port:read()&port.mask~=0 then local shift=kind==a and 16 or 0;return d&~(0xffff<<shift) end
   end)
  end
 elseif game=='valtric' then
  readtap(0xe090,0xe090,'Valtric native jump against ground contact',function(a,d)
   -- The native bullet path at 4691 explicitly ignores jump protection.
   -- Only ground contacts that respect the real jump flag can request one.
   if d~=0 or pc.value~=0x6e46 and pc.value~=0x71d1 and pc.value~=0x2fb0 and pc.value~=0x741a then return end
   if request(1,mem:read_u8(0xe092)==0 and mem:read_u8(0xe0c5)==0 and mem:read_u8(0xf0a2)==0) then return 0x40 end
  end)
 elseif game=='turtship' then
  for i=1,2 do local p=base(i)
   readtap(p,p,'Turtle Ship native Super Thunder before contact',function(a,d)
    if pc.value~=0x53a3 or cpu.state.IX.value~=p or d==0 or mem:read_u8(p+0x1d)&0x80~=0 then return end
    local b=cpu.state.IY.value
    local x=mem:read_u8(p+0x63)+((mem:read_u8(p+0x61)&16)~=0 and 256 or 0)-8
    local ex=mem:read_u8(b+3)+((mem:read_u8(b+1)&16)~=0 and 256 or 0)
    if math.abs(x-ex)>=(opt.small and 6 or 16) or math.abs(mem:read_u8(p+0x62)-8-mem:read_u8(b+2))>=(opt.small and 4 or 10) then return end
    if request(i,mem:read_u8(p+4)&2~=0) then return 0 end
   end)
  end
 elseif game=='aerofgts' then
  local function collision(a,d,mask)
   if pc.value~=0x800449a4 then return end
   local body=cpu.state.t3.value
   for i=1,2 do if mem:read_u32(base(i))==body and mem:read_u32(body+0x6c)&0x29==0 then
    local enemy=cpu.state.a2.value;local first=mem:read_u32(body+0x30);local count=mem:read_u8(body+0x72)
    local efirst=mem:read_u32(enemy+0x30);local ecount=mem:read_u8(enemy+0x72)
    local function cell(r,axis)
     local offset=mem:read_i16(r+axis);local width=mem:read_u16(r+axis+2)
     if opt.small then offset=offset+width//3;width=width==0 and 0 or math.max(1,width-2*(width//3)) end
     return offset,width
    end
    for n=0,count-1 do for m=0,ecount-1 do
     local r=first+n*8;local e=efirst+m*8;local overlap=true
     for axis=0,4,4 do
      local lo,width=cell(r,axis);local elo=mem:read_i16(e+axis);local ew=mem:read_u16(e+axis+2)
      local field=axis==0 and 0x4e or 0x4c
      local x=mem:read_i16(body+field)+lo;local y=mem:read_i16(enemy+field)+elo
      if x~=y and (x<y and y-x>=width or x>y and x-y>=ew) then overlap=false;break end
     end
     if overlap and request(i,mem:read_u8(base(i)+0x66)==0) then
      local shift=(body+0x72-a)*8;return d&~(0xff<<shift)
     end
    end end
   end end
  end
  local actors={};local actor_taps={}
  emu.register_frame_done(function()
   busy=true
   for i=1,2 do local body=mem:read_u32(base(i))
    if actors[i]~=body then
     if actor_taps[i] then actor_taps[i]:remove();actor_taps[i]=nil end
     actors[i]=body
     if body>=0x800d0000 and body<0x800e0000 then actor_taps[i]=readtap(body+0x70,body+0x73,'Aero Fighters Special native bomb before contact',collision) end
    end
   end
   busy=false
  end)
 end
 _G.stg_defence={pending=pending,stock=stock,stats=stats,base=base,inspecting=function() return busy end}
 emu.register_frame_done(function()
  frame=frame+1;busy=true
  for i=1,#cfg.players do local q=pending[i]
   if q then
    if stock(i)<q.stock then
     stats.accepted[i]=stats.accepted[i]+1;for _,f in ipairs(q.buttons) do f:clear_value() end;pending[i]=nil
    elseif game=='p47aces' and (mem:read_u8(0xfee0f843)~=0 or mem:read_u8(0xfee0f8c3)~=0) or game=='dblewing' and mem:read_u16(base(1)+0x228a)~=0 then
     stats.covered[i]=stats.covered[i]+1;for _,f in ipairs(q.buttons) do f:clear_value() end;pending[i]=nil
    elseif frame>=q.deadline then
     -- A rejected native input must not become continuous collision protection.
     stats.failed[i]=stats.failed[i]+1;for _,f in ipairs(q.buttons) do f:clear_value() end;pending[i]=nil;retry_after[i]=frame+60
    else for _,f in ipairs(q.buttons) do f:set_value(1) end end
   end
  end
  busy=false
 end)
end

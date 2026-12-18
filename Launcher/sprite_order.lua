-- Lower player graphics in the video list. No actor or collision fields change.
return function(cfg,screen,mem,cpu,stats,taps)
 local kind=cfg.kind;local undo={};local owners={};local buffer;local apply
 local inverted=false
 if kind=='gxclassic' or kind=='salmndr2' then
  taps[#taps+1]=mem:install_write_tap(0xd4a01c,0xd4a01f,'GX native depth direction',function(a,d,mask)
   if mask&0xffff0000~=0 then inverted=(d>>16)&0x10~=0 end
  end)
 end
 local function change(item,a,v)
  local old=item:read(a)
  if old~=v then
   if kind~='p47' and kind~='edf' then undo[#undo+1]={item,a,old} end
   item:write(a,v);stats.video=stats.video+1
  end
 end
 if kind=='salamand' or kind=='nemesis' then
  buffer=emu.item(cpu.items['0/:spriteram'])
  local first=kind=='salamand' and 0x180000 or 0x56000
  local pc=cpu.state.CURPC or cpu.state.PC
  taps[#taps+1]=mem:install_write_tap(first,first+0xfff,'GX400 native player graphics ownership',function(a)
   if kind=='salamand' and pc.value==0x15ab8 and a%16==2 then
    local owner=cpu.state.A0.value;owners[(a-first)//16]=owner==cfg.players[1].base or owner==cfg.players[2].base
   elseif kind=='nemesis' and pc.value==0x854c and a%16==2 then owners[(a-first)//16]=cpu.state.A6.value==cfg.players[1].base end
  end)
  apply=function()
   local entries={}
   for a=0,buffer.count-8,8 do local v=buffer:read(a);entries[#entries+1]={a=a,v=v,player=not not owners[a//8]} end
   table.sort(entries,function(x,y) if x.player~=y.player then return x.player end;if x.v&255~=y.v&255 then return x.v&255<y.v&255 end;return x.a<y.a end)
   for i,e in ipairs(entries) do change(buffer,e.a,(e.v&0xff00)|(i-1)) end
  end
 elseif kind=='gxclassic' then
  local pc=cpu.state.CURPC or cpu.state.PC
  local build=emu.romname()=='fantjour' and 0x2a2602 or 0x288f30
  for _,p in ipairs(cfg.players) do
   taps[#taps+1]=mem:install_read_tap(p.base+0x1c,p.base+0x1f,'GX native player display priority',function(a,d,mask)
    if pc.value==build and mask&0xffff0000~=0 then stats.video=stats.video+1;return (d&0xffff)|((inverted and 0 or 255)<<16) end
   end)
  end
  return
 elseif kind=='salmndr2' then
  -- The ESC prepends Vic-Viper and Lord British graphics; their native body
  -- cells use character bank $10xx, independently of enemy and weapon cells.
  buffer=emu.item(manager.machine.devices[':'].items['0/m_gx_spriteram'])
  apply=function()
   for a=0,0x7f8,8 do
    local attr=buffer:read(a);local code=buffer:read(a+1)
    if attr&0x8000~=0 and code&0xff00==0x1000 then change(buffer,a,(attr&0xff00)|(inverted and 0 or 255)) end
   end
  end
 elseif kind=='airbustr' then
  local ram=emu.item(manager.machine.devices[':pandora'].items['0/m_spriteram'])
  apply=function()
   if mem:read_u8(0xe663)~=5 and mem:read_u8(0xe677)~=5 then return end
   local data=ram:read_block(0,0x1000);local entries={};local x,y=0,0
   for a=0,0xff8,8 do
    local color=data:byte(a+4);local dx=data:byte(a+5)|((color&1)<<8);local dy=data:byte(a+6)|((color&2)<<7)
    if color&4~=0 then x=(x+dx)&511;y=(y+dy)&511 else x=dx;y=dy end
    local record={data:byte(a+1,a+8)}
    record[4]=(color&0xf8)|((x>>8)&1)|((y>>7)&2);record[5]=x&255;record[6]=y&255
    entries[#entries+1]={a=a,player=a>=0xa00 and a<0xa80,record=record}
   end
   table.sort(entries,function(x,y) if x.player~=y.player then return x.player end;return x.a<y.a end)
   for i,e in ipairs(entries) do for j=1,8 do change(ram,(i-1)*8+j-1,e.record[j]) end end
  end
 elseif kind=='p47' or kind=='edf' then
  local items=manager.machine.devices[':'].items
  local ram=emu.item(items['0/m_buffer2_objectram']);local sprites=emu.item(items['0/m_buffer2_spriteram16'])
  local player={}
  for _,p in ipairs(cfg.players) do player[((p.base&0xffff)-0x8000)//16]=true end
  apply=function()
   local banks={};for index in pairs(player) do banks[(sprites:read(index*8+4)>>6)&3]=true end
   for bank in pairs(banks) do
    local base=bank*0x400;local data=ram:read_block(base*2,0x800);local bodies,others={},{}
    for a=0,0x3fc,4 do
     local group=player[string.unpack('<I2',data,a*2+1)&127] and bodies or others;group[#group+1]=a
    end
    local at=0
    for _,group in ipairs({bodies,others}) do for _,source in ipairs(group) do
     if at~=source then for j=0,3 do change(ram,base+at+j,string.unpack('<I2',data,(source+j)*2+1)) end end
     at=at+4
    end end
   end
  end
 elseif kind=='gradius3' or kind=='thunderx' then
  buffer=emu.item(manager.machine.devices[':k051960'].items['0/m_buffer'])
  if kind=='gradius3' then
   local sub=manager.machine.devices[':sub'];local pc=sub.state.CURPC or sub.state.PC
   taps[#taps+1]=sub.spaces.program:install_write_tap(0x2c0800,0x2c0fff,'Gradius III native graphics ownership',function(a,d,mask)
    if (pc.value==0x8860 or pc.value==0x883c) and (a-0x2c0800)%16==0 then owners[(a-0x2c0800)//16]=sub.state.A0.value==0x201030 end
   end)
  end
  apply=function()
   if kind=='thunderx' then
    owners={}
    for _,p in ipairs(cfg.players) do
     for n=0,mem:read_u8(p.base+6)-1 do local a=mem:read_u16(p.base+0x1e+n*0x20);if a>=0x3c00 and a<0x4000 then owners[(a-0x3c00)//8]=true end end
    end
   end
   local entries={}
   for a=0,1016,8 do local v=buffer:read(a);if v&0x80~=0 then entries[#entries+1]={a=a,v=v,player=not not owners[a//8]} end end
   table.sort(entries,function(x,y) if x.player~=y.player then return x.player end;return (x.v&127)<(y.v&127) end)
   for i,e in ipairs(entries) do change(buffer,e.a,0x80|(i-1)) end
  end
 elseif kind=='gametngk' or kind=='p47aces' then
  -- MS32 reserves fixed graphics records for the two player objects.
  -- Compact only enabled records; retain the native order within both groups.
  local ram=emu.item(manager.machine.devices[':'].items['0/:sprram'])
  local first,last=kind=='gametngk' and 0x6c20 or 0x79c0,kind=='gametngk' and 0x6c5f or 0x79cf
  apply=function()
   local data=ram:read_block(0,ram.count*2);local entries={};local destinations={}
   for a=0,ram.count-8,8 do
    if string.unpack('<I2',data,a*2+1)&4~=0 then
     entries[#entries+1]={a=a,player=a>=first and a<=last};destinations[#destinations+1]=a
    end
   end
   local reverse=mem:read_u32(0xfce00210)&0x8000==0
   table.sort(entries,function(x,y) if x.player~=y.player then return reverse and x.player or not reverse and not x.player end;return x.a<y.a end)
   for i,e in ipairs(entries) do
    local at=destinations[i]
    if at~=e.a then for j=0,7 do change(ram,at+j,string.unpack('<I2',data,(e.a+j)*2+1)) end end
   end
  end
 elseif kind=='vulcan' then
  -- Twin16 moved into a video device after ARCADE 0.262; both buffers use
  -- the same native word layout. The legacy item index may legitimately be 0.
  local video=manager.machine.devices[':video']
  local item=video and video.items['0/:video:spriteram_1'] or manager.machine.devices[':spriteram'].items['0/m_buffered']
  assert(item~=nil,'Twin16 display buffer is unavailable')
  local ram=emu.item(item);local priority
  taps[#taps+1]=mem:install_write_tap(0x14006e,0x14006f,'Vulcan native player graphics slot',function()
   if (cpu.state.CURPC or cpu.state.PC).value==0x6a6c then priority=mem:read_u8(0x140051) end
  end)
  apply=function()
   if not priority then return end
   local data=ram:read_block(0,ram.count*2);local entries={};local dest={}
   for a=0x1800,0x1ffc,4 do if string.unpack('<I2',data,a*2+1)~=0xffff then
    entries[#entries+1]={a=a,player=a==0x1800+priority*4};dest[#dest+1]=a
   end end
   table.sort(entries,function(x,y) if x.player~=y.player then return x.player end;return x.a<y.a end)
   for i,e in ipairs(entries) do if dest[i]~=e.a then for j=0,3 do change(ram,dest[i]+j,string.unpack('<I2',data,(e.a+j)*2+1)) end end end
  end
 elseif kind=='parodius' then
  local bank=0;local busy=false;local pc=cpu.state.CURPC or cpu.state.PC
  taps[#taps+1]=mem:install_write_tap(0x3fc4,0x3fc4,'Parodius native video bank',function(a,d) bank=d end)
  taps[#taps+1]=mem:install_write_tap(0x2000,0x27ff,'Parodius native player graphics',function(a)
   if not busy and bank&2~=0 and a%16==0 and pc.value==0xc584 then owners[(a-0x2000)//16]=cpu.state.X.value==0x1b0 end
  end)
  taps[#taps+1]=mem:install_write_tap(0x3fa6,0x3fa6,'Parodius player graphics order at latch',function()
   local present=false;for _,v in pairs(owners) do present=present or v end;if not present then return end
   busy=true;local oldbank=bank;mem:write_u8(0x3fc4,oldbank|2)
   local entries={};local originals={};local seen={}
   for a=0x2000,0x27f0,16 do
    local attr=mem:read_u8(a);local order=mem:read_u8(a+1)&127
    if attr&128~=0 then
     if seen[order] then originals[#originals+1]={a,attr};mem:write_u8(a,attr&127)
     else seen[order]=true;entries[#entries+1]={a=a,order=order,player=not not owners[(a-0x2000)//16]} end
    end
   end
   table.sort(entries,function(x,y) if x.player~=y.player then return x.player end;return x.order<y.order end)
   for i,e in ipairs(entries) do originals[#originals+1]={e.a+1,mem:read_u8(e.a+1)};mem:write_u8(e.a+1,i-1);stats.video=stats.video+1 end
   mem:write_u8(0x3fc4,oldbank);busy=false
   coroutine.wrap(function() if emu.wait(0) then
    busy=true;local current=bank;mem:write_u8(0x3fc4,current|2)
    for _,e in ipairs(originals) do mem:write_u8(e[1],e[2]) end
    mem:write_u8(0x3fc4,current);busy=false
   end end)()
  end)
  return
 elseif kind=='xexex' then
  -- DMA reads the CPU graphics list during VBlank. Lower only the player Z bytes.
  emu.register_frame_done(function()
   local originals={}
   for _,p in ipairs(cfg.players) do
    local v=mem:read_u16(p.base)
    if v&0x8000~=0 then originals[#originals+1]={p.base,v};mem:write_u16(p.base,(v&0xff00)|255);stats.video=stats.video+1 end
   end
   coroutine.wrap(function() if emu.wait(0) then for _,e in ipairs(originals) do mem:write_u16(e[1],e[2]) end end end)()
  end)
  return
 else return end
 if kind=='p47' or kind=='edf' then
  -- IRQ 2 is acknowledged after the native VBlank display-buffer copy.
  taps[#taps+1]=mem:install_read_tap(0x68,0x69,'MS1 player order after native video latch',function() apply() end)
  return
 end
 local function restore()
  for _,e in ipairs(undo) do e[1]:write(e[2],e[3]) end;undo={}
 end
 emu.register_frame_done(function()
  restore()
  if kind=='gametngk' or kind=='p47aces' or kind=='airbustr' then
   -- The native video callback consumes this RAM before CPU execution resumes.
   apply();coroutine.wrap(function() if emu.wait(0) then restore() end end)();return
  end
  -- Work immediately before the next raster refresh, after native list creation.
  coroutine.wrap(function()
   local delay=screen:time_until_pos(240)-0.0000001
   if delay>0 and emu.wait(delay) then apply() end
  end)()
 end)
end

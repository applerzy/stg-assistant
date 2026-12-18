-- Only video records are reordered. CPU actor RAM remains native.
return function(cfg,screen,mem,cpu,stats,taps)
 local kind=cfg.kind;local pc=cpu.state.CURPC or cpu.state.PC;local undo={};local writing=false
 local function change(item,a,v)
  local old=item:read(a);if old==v then return end
  undo[#undo+1]={item,a,old};item:write(a,v);stats.video=stats.video+1
 end
 local function restore()
  writing=true;for _,e in ipairs(undo) do e[1]:write(e[2],e[3]) end;undo={};writing=false
 end
 local apply
 if kind=='nmk' then
  local ram=emu.item(manager.machine.devices[':'].items['0/m_spriteram_old2'])
  local signatures={};local history={}
  local function identity(record) return record:sub(1,8)..record:sub(11,12)..record:sub(15,16) end
  local first=cfg.sprite_base
  -- Capture exact records while the game's own builder identifies their owner.
  -- Three generations cover the two hardware sprite buffers and current CPU list.
  local pool=assert(cfg.bullet_pool)
  taps[#taps+1]=mem:install_write_tap(first,first+0xfff,'NMK native enemy bullet video ownership',function(a,d,mask)
   if writing or (a-first)%16~=14 then return end
   local owner=cpu.state.A5.value
   if owner<pool[1] or owner>pool[2] or (owner-pool[1])%pool[3]~=0 then return end
   local words={};for n=0,6 do words[#words+1]=string.pack('<I2',mem:read_u16(a-14+n*2)) end
   words[#words+1]=string.pack('<I2',d);signatures[identity(table.concat(words))]=true
  end)
  apply=function()
   local known={};for _,v in ipairs(history) do for k in pairs(v) do known[k]=true end end
   for k in pairs(signatures) do known[k]=true end
   local data=ram:read_block(0,0x1000);local bodies,others,dest={},{},{}
   for a=0,0xff0,16 do
    if string.unpack('<I2',data,a+1)&1~=0 then
     local record=data:sub(a+1,a+16);local list=known[identity(record)] and bodies or others;list[#list+1]=a;dest[#dest+1]=a
    end
   end
   local index=1
   -- Lift only incoming projectiles. Keep the relative order of every other
   -- object, including clouds, ground decorations and both player bodies.
   for _,list in ipairs({others,bodies}) do for _,a in ipairs(list) do
    local at=dest[index];if at~=a then for j=0,7 do change(ram,at//2+j,string.unpack('<I2',data,a+j*2+1)) end end;index=index+1
   end end
   history[#history+1]=signatures;if #history>2 then table.remove(history,1) end;signatures={}
  end
 elseif kind=='deco' then
  local ram=emu.item(cpu.items['0/:spriteram']);local owners={}
  taps[#taps+1]=mem:install_write_tap(0x300000,0x3007ff,'Double Wings native enemy bullet video ownership',function(a)
   if writing or a%8~=0 then return end
   local owner=cpu.state.A1.value
   owners[(a-0x300000)//2]=owner>=0xffa000 and owner<0xffb800 and mem:read_i16(owner+8)<0
  end)
  apply=function()
   local data=ram:read_block(0,0x800);local bodies,others={},{}
   for a=0,0x3fc,4 do local list=owners[a] and bodies or others;list[#list+1]=a end
   local at=0
   for _,list in ipairs({others,bodies}) do for _,a in ipairs(list) do
    if at~=a then for j=0,3 do change(ram,at+j,string.unpack('<I2',data,(a+j)*2+1)) end end;at=at+4
   end end
  end
 elseif kind=='argus' or kind=='valtric' then
  local ram=emu.item(cpu.items['0/:spriteram'])
  local incoming={}
  if kind=='argus' then
   local checks={[0x58b3]=true,[0x5abe]=true,[0x5e28]=true,[0x60f2]=true}
   taps[#taps+1]=mem:install_read_tap(0xe004,0xe004,'Argus native incoming graphics ownership',function()
    if not writing and checks[pc.value] then local a=cpu.state.IY.value-0xf200;if a>=0 and a<0x600 and a%16==0 then incoming[a]=true end end
   end)
  else
   taps[#taps+1]=mem:install_read_tap(0xe092,0xe092,'Valtric native incoming graphics ownership',function()
    if not writing and pc.value==0x4e82 and cpu.state.IX.value==0xf4d0 then local a=cpu.state.IY.value-0xf200;if a>=0 and a<0x600 and a%16==0 then incoming[a]=true end end
   end)
  end
  apply=function()
   local data=ram:read_block(0,0x600);local bodies,others,dest={},{},{}
   for a=0,0x5f0,16 do if data:byte(a+16)~=0 or data:byte(a+12)~=0xf0 then
    local list=incoming[a] and bodies or others;list[#list+1]=a;dest[#dest+1]=a
   end end
   local index=1
   for _,list in ipairs({others,bodies}) do for _,a in ipairs(list) do
    -- The unused eleven bytes contain live game state. Touch only drawing bytes.
    local at=dest[index];for j=11,15 do
     local v=data:byte(a+j+1);if kind=='argus' and j==15 and incoming[a] then v=v&0xf7 end
     change(ram,at+j,v)
    end;index=index+1
   end end
   incoming={}
  end
 elseif kind=='turtle' then
  local ram=emu.item(manager.machine.devices[':spriteram'].items['0/m_buffered'])
  local incoming={}
  for _,p in ipairs(cfg.players) do taps[#taps+1]=mem:install_read_tap(p,p,'Turtle Ship native enemy projectile ownership',function()
   if not writing and pc.value==0x53a3 and cpu.state.IX.value==p then incoming[cpu.state.IY.value-0xd000]=true end
  end) end
  apply=function()
   local data=ram:read_block(0,0x1000);local sequence={};local seen={}
   -- Preserve the final native occurrence of the overlapping hardware banks.
   local native={};for _,r in ipairs({{0x700,0x800},{0xe00,0x1000},{0x800,0xf00},{0,0x700}}) do for a=r[2]-32,r[1],-32 do native[#native+1]=a end end
   for i=#native,1,-1 do local a=native[i];if not seen[a] then table.insert(sequence,1,a);seen[a]=true end end
   local bodies,others={},{}
   local dest={}
   for _,a in ipairs(sequence) do if data:byte(a+3)~=0 and data:byte(a+6)~=0xc3 then
    local list=incoming[a] and bodies or others;list[#list+1]=a;dest[#dest+1]=a
   end end
   local index=1
   for _,list in ipairs({others,bodies}) do for _,a in ipairs(list) do
    local at=dest[index];if at~=a then for _,j in ipairs({0,1,2,3,5}) do change(ram,at+j,data:byte(a+j+1)) end end;index=index+1
   end end
   incoming={}
  end
 else return end
 if kind=='argus' or kind=='valtric' or kind=='deco' then
  local first=kind=='deco' and 0x300000 or 0xf200
  local last=kind=='deco' and 0x3007ff or 0xf7ff
  local function native_access() if not writing and #undo>0 then restore() end end
  taps[#taps+1]=mem:install_read_tap(first,last,'Restore video list before CPU read',native_access)
  taps[#taps+1]=mem:install_write_tap(first,last,'Restore video list before CPU write',native_access)
 end
 emu.register_frame_done(function()
  restore()
  coroutine.wrap(function()
   local target=kind=='deco' and 248 or 240
   local delay=screen:time_until_pos(target)-0.0000001
   if delay>0 and emu.wait(delay) then
    writing=true;apply();writing=false
    -- The next frame-done callback restores immediately after the raster refresh.
    -- A zero-time yield here would restore before the scheduled video consumer.
   end
  end)()
 end)
end

-- Lift only records built by the native hostile-projectile drawing calls.
-- The floating background and the relative order of all other sprites stay native.
return function(screen,mem,cpu,taps)
 local dev=manager.machine.devices[':spritegen'];local code=emu.item(dev.items['0/m_spritecode'])
 local ypos=emu.item(dev.items['0/m_spriteylow']);local ctrl=emu.item(dev.items['0/m_spritectrl'])
 local pc=cpu.state.CURPC or cpu.state.PC;local undo={};local signatures={};local history={}
 local function signature(c,x,y) return string.pack('<I2I2B',c,x,y&255) end
 local function restore() for _,v in ipairs(undo) do v[1]:write(v[2],v[3]) end;undo={} end
 local function change(item,at,value)
  local previous=item:read(at);if previous~=value then undo[#undo+1]={item,at,previous};item:write(at,value) end
 end
 local returns={[0xf960]=true,[0xfa40]=true,[0xfb9c]=true}
 local writes={[0xcd1c]=true,[0xcd76]=true,[0xcf08]=true,[0xcf54]=true}
 taps[#taps+1]=mem:install_write_tap(0xffc12c,0xffc52b,'Twin Eagle native enemy projectile video ownership',function(a,d)
  if not writes[pc.value] or not returns[mem:read_u32(cpu.state.SP.value+2)] then return end
  local offset=a-0xffc12c;local bank=mem:read_u16(0xffcdac)
  signatures[signature(mem:read_u16(0xe00000+bank+offset),mem:read_u16(0xe00400+bank+offset),d)]=true
 end)
 emu.register_frame_done(function()
  restore()
  coroutine.wrap(function()
   local delay=screen:time_until_pos(240)-0.0000001
   if delay<=0 or not emu.wait(delay) then return end
   local known={};for _,set in ipairs(history) do for s in pairs(set) do known[s]=true end end
   for s in pairs(signatures) do known[s]=true end
   history[#history+1]=signatures;if #history>2 then table.remove(history,1) end;signatures={}
   if next(known)==nil then return end
   local c=ctrl:read(1);local bank=((c~((~c)<<1))&0x40)~=0 and 0x1000 or 0
   local records={};local bullets,others={},{};local last=-1
   for i=0,511 do
    local r={code:read(bank+i),code:read(bank+0x200+i),ypos:read(i)};records[i]=r
    if known[signature(r[1],r[2],r[3])] then bullets[#bullets+1]=i;last=i end
   end
   if last>=0 then
    local selected={};for _,i in ipairs(bullets) do selected[i]=true end
    for i=0,last do if not selected[i] then others[#others+1]=i end end
    local at=0
    for _,list in ipairs({bullets,others}) do for _,i in ipairs(list) do
     local r=records[i];change(code,bank+at,r[1]);change(code,bank+0x200+at,r[2]);change(ypos,at,r[3]);at=at+1
    end end
   end
  end)()
 end)
end

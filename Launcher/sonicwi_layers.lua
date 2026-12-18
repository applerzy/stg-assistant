-- Neo Geo resolves visibility from physical sprite order on each scanline.
-- Move whole projectile chains and keep every other visible chain in order.
return function(cfg,mem,screen,taps,stats)
 local vram=emu.item(manager.machine.devices[':spritegen'].items['0/m_videoram'])
 local saved={}
 local waiting,dirty,frame=false,false,0
 stats.layer_frames=0
 local function restore()
  if not next(saved) then return end
  if screen:time_until_pos(240)<screen:time_until_pos(16) then
   stats.visible_restore=(stats.visible_restore or 0)+1
  end
  for at,value in pairs(saved) do vram:write(at,value) end
  saved={}
 end
 local function set(at,value)
  local old=vram:read(at)
  if old~=value then saved[at]=old;vram:write(at,value) end
 end
 local function in_ram(addr)
  return addr>=0x100000 and addr<0x10ff80
 end
 local function draw_projectiles_last()
  local first,projectiles=381,{}
  local root=mem:read_u32(cfg.projectile_list)
  if not in_ram(root) then return end
  local actor=mem:read_u32(root+4)
  for _=1,mem:read_u16(root+0x16) do
   if not in_ram(actor) then break end
   if mem:read_u32(actor+cfg.actor_type)==cfg.projectile_type then
    local sprite=mem:read_u32(actor+cfg.sprite)
    if in_ram(sprite) then
     local slot=mem:read_u16(sprite+2)
     if slot>0 and slot<381 then first=math.min(first,slot);projectiles[slot]=true end
    end
   end
   actor=mem:read_u32(actor+cfg.actor_next)
  end
  local stable,front,slots={},{},{}
  local active
  local displaced=false
  for slot=first,380 do
   local control=vram:read(0x8200+slot)
   if control&0x40==0 then
    active=control&0x3f~=0
    if active and not projectiles[slot] and #front>0 then displaced=true end
   end
   if active then
    slots[#slots+1]=slot
    if control&0x40==0 then active=projectiles[slot] and front or stable end
    active[#active+1]=slot
   end
  end
  if not displaced then return end
  -- Take a snapshot before either source or destination is changed.
  local changes={}
  local index=1
  for _,group in ipairs({stable,front}) do
   for _,slot in ipairs(group) do
    local dst=first+index-1
    if slot~=dst then
     local record={dst=dst, vram:read(0x8000+slot),vram:read(0x8200+slot),vram:read(0x8400+slot)}
     for word=0,63 do record[4+word]=vram:read(slot*64+word) end
     changes[#changes+1]=record
    end
    index=index+1
   end
  end
  for _,entry in ipairs(changes) do
   local slot=entry.dst
   set(0x8000+slot,entry[1]);set(0x8200+slot,entry[2]);set(0x8400+slot,entry[3])
   for word=0,63 do set(slot*64+word,entry[4+word]) end
  end
  for _,slot in ipairs(slots) do
   if slot>=first+#slots then set(0x8200+slot,0) end
  end
  stats.layer_frames=stats.layer_frames+1
 end
 local function visible()
  return screen:time_until_pos(240)<screen:time_until_pos(16)
 end
 local function native_access()
  dirty=true
  if not next(saved) then return end
  restore()
  if waiting or not visible() then return end
  waiting=true
  local current=frame
  coroutine.wrap(function()
   repeat
    dirty=false
    if not emu.wait(0.0002) then waiting=false;return end
   until not dirty or frame~=current
   waiting=false
   if frame==current and visible() then draw_projectiles_last() end
  end)()
 end
 taps[#taps+1]=mem:install_read_tap(0x3c0000,0x3c0003,'Restore native Neo Geo video before CPU access',native_access)
 taps[#taps+1]=mem:install_write_tap(0x3c0000,0x3c0003,'Restore native Neo Geo video before CPU access',native_access)
 emu.register_frame_done(function()
  frame=frame+1
  restore()
  coroutine.wrap(function()
   local delay=screen:time_until_pos(16)-0.0000001
   if delay>0 and emu.wait(delay) then draw_projectiles_last() end
  end)()
 end)
end

-- Lift native enemy-bullet packets only. Preserve the order of all other actors
-- and the positions of background/UI commands in the PSX DMA chain.
return function(cfg,mem,cpu,stats,taps)
 local pc=cpu.state.CURPC or cpu.state.PC;local busy=false;local active;local packets={};local buffers={};local bullets
 emu.register_frame_done(function() bullets=nil end)
 local function native_bullets()
  if bullets then return bullets end
  bullets={};local handle=mem:read_u32(0x800f1094)
  if handle<0x80000000 or handle>=0x80200000 then return bullets end
  local actor=mem:read_u32(handle)
  while actor>=0x800d0000 and actor<0x800e0000 and not bullets[actor] do
   bullets[actor]=true;actor=mem:read_u32(actor+4)
  end
  return bullets
 end
 local function watch_buffer()
  local first=mem:read_u32(0x800af64c)+0x70
  if first<0x80000000 or first>=0x80200000 or buffers[first] then return end
  buffers[first]=true
  taps[#taps+1]=mem:install_read_tap(first,first+0x3ff,'PSX native actor packet identity',function()
   if not busy and active~=nil and pc.value==0x80066f40 then packets[cpu.state.a1.value&0x1fffff]=active end
  end)
 end
 taps[#taps+1]=mem:install_read_tap(0x800d0000,0x800dffff,'PSX native actor rendering phase',function(a)
  if busy then return end
  local at=pc.value
  if at==0x80035900 or at==0x80035b70 or at==0x80035e78 or at==0x800361e4 then active=nil;return end
  if at>=0x80035730 and at<=0x800358e4 or at==0x80035b2c or at==0x80035e34 or at==0x8003619c then
   local owner=cpu.state.s0.value
   if a~=owner+0x4c then return end
   busy=true
   -- Native incoming bullets belong to group 8.
   -- Player flags also encode a pilot number, so exclude real player pointers.
   active=native_bullets()[owner]==true
   for _,p in ipairs(cfg.players) do if mem:read_u32(p)==owner then active=false end end
   watch_buffer();busy=false
  end
 end)
 taps[#taps+1]=mem:install_write_tap(0x1f8010a0,0x1f8010a3,'PSX player packets before GPU transfer',function(a,d,mask)
  if busy or next(packets)==nil then return end
  local head=d&0xffffff;local known=false
  for base in pairs(buffers) do local first=base&0x1fffff;if head>=first and head<first+0x400 then known=true end end
  if not known then return end
  busy=true
  local first=head;local chain={};local selected={};local bodies,others={},{};local address=first;local seen={}
  while address~=0xffffff do
   assert(address<0x200000 and address%4==0 and not seen[address],'Invalid native PSX GPU packet chain')
   seen[address]=true
   local tag=mem:read_u32(address);chain[#chain+1]={address=address,tag=tag}
   if packets[address]~=nil then
    selected[#selected+1]=#chain;local group=packets[address] and bodies or others;group[#group+1]=chain[#chain]
   end
   address=tag&0xffffff
  end
  if #bodies>0 and #others>0 then
   local index=1
   for _,group in ipairs({others,bodies}) do for _,entry in ipairs(group) do chain[selected[index]]=entry;index=index+1 end end
   -- Keep the DMA head itself fixed; only links between existing packets change.
   assert(chain[1].address==first,'Native PSX DMA head must be an ordering-table entry')
   for i,entry in ipairs(chain) do
    local next_address=chain[i+1] and chain[i+1].address or 0xffffff
    if entry.tag&0xffffff~=next_address then
     mem:write_u32(entry.address,(entry.tag&0xff000000)|next_address);stats.video=stats.video+1
    end
   end
  end
  packets={};active=nil;busy=false
 end)
end

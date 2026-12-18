-- Bee Storm has a separate IGS engine. The native handler spends its own resource.
return function(cfg,opt,mem,screen,draw)
 local function bytes(address,value,write)
  for n=1,#value,2 do
   local expected=tonumber(value:sub(n,n+1),16);local a=address+(n-1)/2
   if write then mem:write_direct_u8(a,expected) else assert(mem:read_u8(a)==expected,'Bee Storm ROM version mismatch') end
  end
 end
 if opt.auto then
  local hook=cfg.native_hook
  bytes(hook.address,hook.before,false)
  bytes(hook.body_address,string.rep('00',#hook.body/2),false)
  bytes(hook.body_address,hook.body,true)
  bytes(hook.address,hook.entry,true)
 end
 _G.stg_cave={config=cfg,stats={hits={0,0},failed={0,0}}}
 emu.register_frame_done(function()
  if opt.dot then for i=0,1 do
   local base=cfg.base+i*cfg.stride
   if mem:read_u16(base)==4 then draw(screen,mem:read_u16(base+cfg.x),mem:read_u16(base+cfg.y),i) end
  end end
 end)
end

-- RayCrisis native full-gauge bomb, draft.
if _G.stg_raycris then return end
local f=assert(io.open(os.getenv('STG_OPTIONS'),'rb'));local opt=require('json').parse(f:read('*a'));f:close()
local mc=manager.machine;local cpu=mc.devices[':maincpu'];local m,r=cpu.spaces.program,cpu.state
local ts,pending,failed,release,buttons={},{},{},{},{}
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local draw=dofile(folder..'/hitpoint_style.lua');local screen=mc.screens[':screen']
local queued,prior,core,points={},{},{},{}
local frame=0
for i,tag in ipairs({':P1',':P2'}) do for _,b in pairs(mc.ioport.ports[tag].fields) do if b.mask==64 then buttons[i]=b end end end
for i,p in ipairs({0x801e66f0,0x80208948}) do
 ts[#ts+1]=m:install_read_tap(p+0x30,p+0x33,'RayCrisis native pilot model matrix',function(a,d,mask)
  if r.CURPC.value==0x80087710 then
   local z=r.trz.value;local x,y=r.trx.value,r.try.value
   if x>=0x80000000 then x=x-0x100000000 end;if y>=0x80000000 then y=y-0x100000000 end
   if z>0 and z<0x80000000 then
    local h=r.h.value;queued[i]={x=math.floor(r.ofx.value/65536+x*h/z)+160,y=math.floor(r.ofy.value/65536+y*h/z)+120,worldx=m:read_i32(p+0xc),worldy=m:read_i32(p+0x10),z=z,h=h,half=256}
   end
  end
 end)
 ts[#ts+1]=m:install_read_tap(p+0xc,p+0x13,'RayCrisis native received body centre',function(a,d,mask)
  local pc=r.CURPC.value;local q=core[i];if opt.small and q then if (pc==0x800322f4 or pc==0x80030d90) and a==p+0xc then return q.worldx&0xffffffff elseif (pc==0x80032318 or pc==0x80030d64) and a==p+0x10 then return q.worldy&0xffffffff end end
 end)
 ts[#ts+1]=m:install_write_tap(p+0xc64,p+0xc83,'RayCrisis native received rectangles',function(a,d,mask)
  if not opt.small then return end
  local pc=r.CURPC.value;local q=core[i];local x=q and q.worldx or m:read_i32(p+0xc);local y=q and q.worldy or m:read_i32(p+0x10);local h=q and q.half or 256
  if pc==0x800875d4 then return (x+h)&0xffffffff
  elseif pc==0x800875bc then return (y+h)&0xffffffff
  elseif pc==0x800875a8 or pc==0x800875b0 or pc==0x80085320 or pc==0x80085328 then return h*2
  elseif pc==0x800875ec then return (x-h)&0xffffffff
  elseif pc==0x800875c8 then return (y-h)&0xffffffff end
 end)
end
for i,p in ipairs({0x801e66f0,0x80208948}) do
 ts[#ts+1]=m:install_read_tap(p+0x2a90,p+0x2a93,'RayCrisis native received injury',function(a,d,mask)
  if r.CURPC.value~=0x80086e30 then return end
  if m:read_u8(0x801e66ea)~=0 then if pending[i] then pending[i]=nil;release[i]=true;print('NATIVE_SHARED_PROTECTION',frame,i) end;failed[i]=nil;return d end
  if failed[i] then local hurt=failed[i];failed[i]=nil;return d|(hurt<<16) end
  local hurt=(d>>16)&255
  if pending[i] then return d&~0xff0000 end
  if opt.auto and hurt~=0 and m:read_u32(p+0xca4)>=0x100000 and m:read_u8(0x801e66ea)==0 and m:read_u16(p+0xcb0)==0 then
   pending[i]={at=frame,hurt=hurt};print('AUTO_REQUEST',frame,i,hurt);return d&~0xff0000
  end
 end)
 ts[#ts+1]=m:install_write_tap(p+0xca4,p+0xca7,'RayCrisis real bomb energy debit',function(a,d,mask)
  if pending[i] and r.CURPC.value==0x80098d18 and d==0 then pending[i]=nil;release[i]=true;print('NATIVE_BOMB',frame,i) end
 end)
end
emu.register_frame_done(function()
 frame=frame+1
 for i,p in ipairs({0x801e66f0,0x80208948}) do
  core[i]=prior[i] or queued[i] or core[i];prior[i]=queued[i];points[i]=nil;local q=core[i]
  if q and m:read_u8(p+0x2a90)~=0 and m:read_u8(p+0x2aa9)~=0 and q.x>=0 and q.x<screen.width and q.y>=0 and q.y<screen.height then points[i]=q;if opt.dot then draw(screen,q.x,q.y,i-1) end end
 end
 for i in pairs(release) do buttons[i]:clear_value();release[i]=nil end
 for i,e in pairs(pending) do local age=frame-e.at
  if m:read_u8(0x801e66ea)~=0 then pending[i]=nil;release[i]=true;print('NATIVE_SHARED_PROTECTION',frame,i)
  elseif age>=8 then failed[i]=e.hurt;pending[i]=nil;release[i]=true;print('AUTO_REJECT',frame,i)
  else buttons[i]:set_value(age>=2 and age<=3 and 1 or 0) end
 end
end)
_G.stg_raycris={taps=ts,pending=pending,core=core,points=points,queued=queued}

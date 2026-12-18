-- RayStorm: received damage, native A+B, model projection and hostile projectile order.
if _G.stg_raystorm_draft then return end
local f=assert(io.open(os.getenv('STG_OPTIONS'),'rb'));local opt=require('json').parse(f:read('*a'));f:close()
local mc=manager.machine;local cpu=mc.devices[':maincpu'];local m,r=cpu.spaces.program,cpu.state
local taps,pending,failed,buttons={},{},{},{}
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local draw=dofile(folder..'/hitpoint_style.lua');local screen=mc.screens[':screen']
local queued,prior,core,points={},{},{},{}
local frame=0
local release={}
for i,tag in ipairs({':P1',':P2'}) do buttons[i]={};for _,b in pairs(mc.ioport.ports[tag].fields) do if b.mask==16 or b.mask==32 then buttons[i][#buttons[i]+1]=b end end end
for i,root in ipairs({0x80213b7c,0x80215fdc}) do
 taps[#taps+1]=m:install_write_tap(root+0x24,root+0x27,'RayStorm native model origin projection',function(a,d,mask)
  if r.CURPC.value==0x8013e964 then
   local x,y=d&65535,d>>16;x=x>=32768 and x-65536 or x;y=y>=32768 and y-65536 or y
   queued[i]={x=x+160,y=y+120,worldx=m:read_i32(root+8),worldy=m:read_i32(root+12)}
  end
 end)
 taps[#taps+1]=m:install_read_tap(root+0x34,root+0x37,'RayStorm received sphere visible centre',function(a,d,mask)
  local pc=r.CURPC.value;local q=core[i]
  if opt.small and q and (pc==0x80034d80 or pc==0x80034d94) then return (((q.worldy>>5)&65535)<<16)|((q.worldx>>5)&65535) end
 end)
 taps[#taps+1]=m:install_read_tap(root+0x28,root+0x2b,'RayStorm native injury decision',function(a,d,mask)
  if r.CURPC.value~=0x8002e480 then return end
  if m:read_i16(0x801d0390)>=0 then pending[i]=nil;failed[i]=nil;release[i]=true;return d end
  if failed[i] then failed[i]=nil;return d|0x100 end
  if pending[i] then return d&~0x100 end
  if opt.auto and d&0x100~=0 and m:read_u16(root+0x92)==0x1000 then pending[i]=frame;print('AUTO_REQUEST',frame,i);return d&~0x100 end
 end)
 taps[#taps+1]=m:install_write_tap(root+0x90,root+0x93,'RayStorm real bomb gauge debit',function(a,d,mask)
  if r.CURPC.value==0x8004103c and mask&0xffff0000~=0 and d&0xffff0000==0 then print('NATIVE_BOMB',frame,i,m:read_u16(root+0x92));pending[i]=nil;release[i]=true end
 end)
 taps[#taps+1]=m:install_read_tap(root+0x38,root+0x3b,'RayStorm received sphere radius',function(a,d,mask)
  if opt.small and r.CURPC.value==0x80034dbc then return (d&0xffff0000)|2 end
 end)
 local pcs={ [0x80034e3c]=0x44,[0x80034e54]=0x48,[0x80034e6c]=0x3c,[0x80034e84]=0x40,[0x80034ed4]=0x44,[0x80034eec]=0x48,[0x80034f04]=0x3c,[0x80034f1c]=0x40 }
 taps[#taps+1]=m:install_read_tap(root+0x3c,root+0x4b,'RayStorm received projectile rectangle',function(a,d,mask)
  if not opt.small then return end
  local off=pcs[r.CURPC.value];if not off or a~=root+off then return end
  local axis=(off==0x3c or off==0x40) and 8 or 12
  return ((core[i] and (axis==8 and core[i].worldx or core[i].worldy) or m:read_u32(root+axis))+((off==0x3c or off==0x44) and -512 or 512))&0xffffffff
 end)
end
-- Only native hostile projectile renderers use this ordering override.
local hostile_ot={ [0x8006d868]=true,[0x8006dc34]=true,[0x8006df70]=true,[0x8006e2d0]=true,[0x8006e7c4]=true,[0x8006f098]=true,[0x8006f0c0]=true,[0x8006fcb8]=true,[0x80070538]=true }
taps[#taps+1]=m:install_read_tap(0x801d016c,0x801d016f,'RayStorm hostile projectile foreground',function(a,d)
 if hostile_ot[r.CURPC.value] then return (d-(r.a0.value<<2)+4)&0xffffffff end
end)
emu.register_frame_done(function()
 frame=frame+1
 for i,root in ipairs({0x80213b7c,0x80215fdc}) do
  core[i]=prior[i] or queued[i] or core[i];prior[i]=queued[i]
  points[i]=nil;local q=core[i]
  if q and m:read_u16(root+0x64)>0 and m:read_u16(root+2)~=65535 and q.x>=0 and q.x<screen.width and q.y>=0 and q.y<screen.height then points[i]=q;if opt.dot then draw(screen,q.x,q.y,i-1) end end
 end
 for i in pairs(release) do for _,b in ipairs(buttons[i]) do b:clear_value() end;release[i]=nil end
 for i,p in pairs(pending) do
  local age=frame-p
  if m:read_i16(0x801d0390)>=0 then pending[i]=nil;release[i]=true
  elseif age>8 then pending[i]=nil;failed[i]=true;release[i]=true;print('AUTO_REJECT',frame,i)
  else for _,b in ipairs(buttons[i]) do b:set_value(age>=2 and 1 or 0) end end
 end
end)
_G.stg_raystorm_draft={taps=taps,pending=pending,failed=failed,points=points,core=core,queued=queued}

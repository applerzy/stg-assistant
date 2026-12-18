if _G.stg_gdarius2 then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(os.getenv('STG_OPTIONS'),'rb'));local opt=require('json').parse(f:read('*a'));f:close()
local machine=manager.machine;local cpu=machine.devices[':maincpu'];local m,r=cpu.spaces.program,cpu.state
local screen=machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local players={0x8015f110,0x8015f820};local taps,core,queued,points={},{},{},{}
for i,p in ipairs(players) do
 taps[#taps+1]=m:install_write_tap(p+0x18,p+0x1b,'Latch native player projection',function(_,d)
  if (m:read_u8(p+0x16d)<2 or m:read_u8(p+0x16d)>5) then return end
  local x,y=d&65535,(d>>16)&65535;x=x>=32768 and x-65536 or x;y=y>=32768 and y-65536 or y
  queued[i]={x=x,y=y,worldx=m:read_i32(p+8),worldy=m:read_i32(p+12),z=m:read_i16(p+0x94),radius=3}
 end)
 taps[#taps+1]=m:install_read_tap(p+0x8c,p+0x93,'Refine native received spheres',function(at,d,mask)
  if not opt.small then return end
  local pc=r.CURPC.value;local q=core[i]
  if at==p+0x90 and (pc==0x800749f0 or pc==0x80075e78) then return (d&0xffff0000)|3 end
  if q and at==p+0x8c and (pc==0x800749a8 or pc==0x800749bc or pc==0x80075e34 or pc==0x80075e48) then return ((q.worldy&65535)<<16)|(q.worldx&65535) end
 end)
end
_G.stg_gdarius2={taps=taps,options=opt,core=core,points=points}
local pending,guard,failed={},{},{}
local frame=0;local buttons={}
for i,tag in ipairs({':P1',':P2'}) do for _,f in pairs(machine.ioport.ports[tag].fields) do if f.mask==0x20 then buttons[i]=f end end end
for i,p in ipairs(players) do
 taps[#taps+1]=m:install_read_tap(p+4,p+7,'Native unified received harm',function(_,d)
  if r.CURPC.value~=0x8008c9e4 then return end
  if type(failed[i])=='number' then local hurt=failed[i];failed[i]=true;return d|hurt end
  local hurt=d&0x34
  if hurt==0 then return end
  if pending[i] or guard[i] and frame<guard[i] then return d&~0x34 end
  if opt.auto and not failed[i] and m:read_u8(p+0x16d)==3 and m:read_u16(p+0x682)>0 and m:read_u32(p+0x684)&0x200~=0 and m:read_u16(p+0x172)==0 then
   pending[i]={frame=frame,hurt=hurt,stock=m:read_u16(p+0x682)}
   return d&~0x34
  end
 end)
 taps[#taps+1]=m:install_write_tap(p+0x680,p+0x683,'Confirm native captured-enemy sacrifice',function(_,d,mask)
  if pending[i] and r.CURPC.value==0x80029d68 and mask&0xffff0000~=0 and d>>16==0 then pending[i].accepted=true end
 end)
end
_G.stg_gdarius2.pending=pending;_G.stg_gdarius2.guard=guard
-- The dedicated hostile projectile pool uses this sprite renderer. Preserve all other drawing order.
taps[#taps+1]=m:install_read_tap(0x80101634,0x80101637,'G Darius native hostile projectile foreground',function(a,d)
 if r.CURPC.value~=0x800a71dc then return end
 local sp=r.sp.value;local actor=m:read_u32(sp+0x14)
 local caller=m:read_u32(sp+0x30)
 if (caller~=0x8001e238 and caller~=0x8001e4b8) or actor<0x80152af0 or actor>=0x8015f0f0 or (actor-0x80152af0)%0x18c~=0 then return end
 local depth=r.a0.value&65535;depth=depth>=32768 and depth-65536 or depth
 return (d-((depth>>4)<<2)+4)&0xffffffff
end)
local prior={}
emu.register_frame_done(function()
 frame=frame+1
 for i,p in ipairs(players) do
 local event=pending[i]
 if event then
  local age=frame-event.frame
  if event.accepted then guard[i]=frame+30;pending[i]=nil;buttons[i]:clear_value()
  elseif age>=8 then failed[i]=event.hurt;pending[i]=nil;buttons[i]:clear_value()
  else buttons[i]:set_value(age>=2 and age<=3 and 1 or 0) end
 end
 if m:read_u16(p+0x172)>0 then failed[i]=nil end
 core[i]=prior[i] or queued[i] or core[i];prior[i]=queued[i]
 points[i]=nil
 local q=core[i]
 if q and (m:read_u8(p+0x16d)>=2 and m:read_u8(p+0x16d)<=5) and q.x>=0 and q.x<screen.width and q.y>=0 and q.y<screen.height then points[i]={x=q.x,y=q.y};if opt.dot then draw(screen,q.x,q.y,i-1) end end
 end
end)

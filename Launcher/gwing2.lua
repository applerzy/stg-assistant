-- Giga Wing 2 / NAOMI, Japanese EPR-22270, MAME 0.289
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'))
file:close()
local report={points={},consumed=0,small=0,rejected=0,attempts=0}
_G.stg_gwing2=report
local machine=manager.machine
local mem=machine.devices[':maincpu'].spaces.program
local screen=machine.screens[':screen']
local function u(a) return mem:read_u32(a) end
local function ram(p) return p>=0xc000000 and p<0xd000000 and p%4==0 end
local function fl(a) return (string.unpack('<f',string.pack('<I4',u(a)))) end
local function ptr(a) if not ram(a) then return 0 end local p=u(a) return ram(p) and p or 0 end
-- Follow the selected mesh and active node as in 0x0c02d26e/0x0c02d05c.
-- Only the core sphere is narrowed. Other shapes and RF geometry are untouched.
local function radius(p)
 local mesh=ptr(p+0xc0)
 if mesh==0 then return end
 local parts=ptr(mesh+24)
 if parts==0 then return end
 local node=ptr(parts+12*u(mesh+36)+8)
 if node==0 then return end
 node=ptr(node+12)
 if node==0 then return end
 local shapes=ptr(node+0xac)
 if shapes==0 then return end
 local shape=ptr(shapes+4*u(node+0xb0))
 local spheres=ptr(shape+12)
 local sphere=ptr(spheres)
 if sphere~=0 then return sphere+28 end
end
local draw=dofile(dir..'/hitpoint_style.lua')
-- The shared callback owner is P1 on both sides. The damage target is
-- per-player: SH4 0x0c02cb62 stores the address of the object's +0x48 field.
local function player(n,list)
 for j=0,1 do
  local h=ptr(list+0x81418+j*4)
  if h~=0 and u(h+8)==(0x2000<<n) then
   local p=ptr(h)-72
   if ram(p) and u(p+20)==n then return p,h end
  end
 end
end
local history={}
local pending={}
local function step(n,frame)
 report.points[n]=nil
 local game=ptr(0xc118f28)
 local list=ptr(ptr(0xc118f04)+20)
 if game==0 or list==0 then
  if pending[n] then pending[n].button:clear_value() pending[n]=nil end
  history[n]=nil
  return
 end
 local p,h=player(n,list)
 if not p and pending[n] then p=pending[n].p h=0 end
 if not p then history[n]=nil return end
 local life=u(game+0x2b4+n*4)
 local stock=u(game+0x2c4+n*4)
 local flags=u(p+72)
 local inv=u(p+4)
 if opt.small then
  local r=radius(p)
  if r and u(r)==0x40800000 then
   mem:write_u32(r,0x3f800000)
   report.small=report.small+1
  end
 end
 local x,y,z=0,0,0
 if h~=0 then x=340+fl(h+24) y=250-fl(h+28) z=fl(h+36) end
 -- PVR output is displayed two frames after collision submission.
 if opt.dot then
  history[n]=history[n] or {}
  local q=history[n]
  local prev=q[frame-2]
  if prev then report.points[n]=prev draw(screen,prev[1],prev[2],n) end
  q[frame-2]=nil
  if h~=0 and u(p+0x2dc)==0xc058cfe and z>0 then q[frame]={x,y} end
 end
 -- 0x0c058b8c consumes the hit next tick. Defer only until real B stock
 -- falls, otherwise replay the exact pending bits and let the game decide.
 if not opt.auto then return end
 local button=machine.ioport.ports[':P'..(n+1)].fields['P'..(n+1)..' Button 2']
 local q=pending[n]
 if q then
  if stock<q.stock and life==q.life then
   button:clear_value() pending[n]=nil report.consumed=report.consumed+1
  elseif frame-q.frame>=10 or life~=q.life then
   button:clear_value() pending[n]=nil
   if life==q.life then mem:write_u32(p+72,flags|q.hit) end
   report.rejected=report.rejected+1
  else
   mem:write_u32(p+72,flags&~0x60000)
  end
 elseif u(p+0x2dc)==0xc058cfe and inv==0 and flags&0x60000~=0 and stock>0 and life>0 then
  pending[n]={button=button,p=p,frame=frame,hit=flags&0x60000,stock=stock,life=life}
  mem:write_u32(p+72,flags&~0x60000)
  button:set_value(1)
  report.attempts=report.attempts+1
 end
end
local frame=0
emu.register_frame_done(function()
 frame=frame+1
 if u(0xc058bfc)~=0x60000 then return end
 for n=0,1 do step(n,frame) end
end,'frame')

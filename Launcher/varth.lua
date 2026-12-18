-- Varth (World, CPS1): use the original damage tables and the original bomb input.
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'));local opt=require('json').parse(f:read('*a'));f:close()
local m=manager.machine;local c=m.devices[':maincpu'];local mem=c.spaces.program
local pc=c.state.CURPC or c.state.PC
local scr=m.screens[':screen'];local draw=dofile(dir..'/hitpoint_style.lua')
local buf=emu.item(m.devices[':'].items['0/m_buffered_obj'])
local flip=emu.item(m.devices[':'].items['0/m_flip_screen_x'])
local players={0xff8300,0xff8400}
local result={taps={},small={0,0},automatic={0,0},points={},opt=opt}
_G.stg_varth=result
local fno=0
local seen,history,guard={},{},{}
local pulse=0
local function s16(w) return ((w+32768)&65535)-32768 end
local hullbase=0x826d6
local rows={}
for a=hullbase,0x82874,8 do
 local ym,yw,xm,xw=mem:read_i16(a),mem:read_u16(a+2),mem:read_i16(a+4),mem:read_u16(a+6)
 rows[a]={ym,yw,xm,xw}
end
local function pose(p)
 local gfx=mem:read_u32(p+0x14)&0xffffff
 if gfx>0 and gfx<0x100000 then return rows[hullbase+8*mem:read_u8(gfx+5)] end
end
local function combat(t)
 return t>=0x81c5e and t<=0x81d84 or t>=0x81e84 and t<=0x81f64
 or t>=0x82008 and t<=0x820e8 or t>=0x821b0 and t<=0x8228a
end
local shape_entries={
 [0x81c64]=true,[0x81cbc]=true,[0x81d18]=true,[0x81d4e]=true,
 [0x81e8a]=true,[0x81efa]=true,[0x81f2e]=true,
 [0x8200e]=true,[0x8207e]=true,[0x820b2]=true,
 [0x821b6]=true,[0x82220]=true,[0x82254]=true,
}
local function smallrect(ym,yw,xm,xw)
 return math.floor(ym+math.max(0,yw-1)/2),math.min(1,yw),math.floor(xm+math.max(0,xw-1)/2),math.min(1,xw)
end
if opt.small or opt.auto then
 result.taps[#result.taps+1]=mem:install_read_tap(hullbase,0x82875,'Varth original hull-only damage rectangle',function(a,d,k)
  if k~=0xffff or not combat(pc.value) then return end
  local p=c.state.A6.value&0xffffff
  if p~=players[1] and p~=players[2] then return end
  if opt.auto and shape_entries[pc.value] then
   local e=c.state.A2.value&0xffffff
   local a0=c.state.A0.value&0xffffff
   if e>=0xffa000 and e<=0xffffbe and a0>=0x8f246 and a0<0x91000 and a0&1==0 then
    local i=p==players[1] and 1 or 2
    local key=e*2+i
    local hazard=seen[key]
    if not hazard or hazard.frame~=fno then hazard={e=e,frame=fno,shapes={}};seen[key]=hazard end
    hazard.shapes[a0]=true
   end
  end
  if opt.small then
   local off=(a-hullbase)%8;local b=rows[a-off]
   if not b then return end
   local y,h,x,w=smallrect(table.unpack(b))
   local v=off==0 and y or off==2 and h or off==4 and x or w
   local ix=p==players[1] and 1 or 2
   result.small[ix]=result.small[ix]+1
   return v&0xffff
  end
 end)
end
if opt.auto then
 result.taps[#result.taps+1]=mem:install_read_tap(0x8f246,0x8f6e5,'Varth original pod-intercept candidates',function(a,d,k)
  local t=pc.value
  if t~=0x81b08 and t~=0x81b5c then return end
  local e=c.state.A2.value&0xffffff
  local pod=c.state.A6.value&0xffffff
  if e>=0xffa000 and pod>=0xffad8e and pod<=0xffaf0e then guard[e*2+(pod>=0xffae8e and 2 or 1)]={pod,fno} end
 end)
 result.taps[#result.taps+1]=mem:install_read_tap(0x800000,0x800001,'Varth native P1/P2 bomb switch',function(_,d,k)
  if pulse~=0 then return d&~(pulse&k) end
 end)
end
local function shape(e)
 local gfx=mem:read_u32(e+0x14)&0xffffff
 if gfx==0 or gfx>=0x100000 then return end
 local a=0x8f246+8*mem:read_u8(gfx+5)
 return mem:read_i16(a),mem:read_u16(a+2),mem:read_i16(a+4),mem:read_u16(a+6)
end
local function within(dx,dy,xm,xw,ym,yw,ex,ew,ey,eh)
 return dx+ex<=xm+xw and dx+ex+ew>=xm and dy+ey<=ym+yw and dy+ey+eh>=ym
end
local function imminent(i,p)
 if mem:read_u8(p)~=1 or mem:read_u16(p+4)~=0x0202 or mem:read_u8(p+0xb3)==0
 or mem:read_u8(0xff82b3)~=0 or mem:read_u16(p+0xb4)~=0 or mem:read_u8(0xff0b13)~=0 then return false end
 local b=pose(p);if not b then return false end
 local ym,yw,xm,xw=table.unpack(b)
 if opt.small then ym,yw,xm,xw=smallrect(ym,yw,xm,xw) end
 local x,y=mem:read_i16(p+8),mem:read_i16(p+12)
 local best=5
 for key,hazard in pairs(seen) do
  local e=hazard.e
  if fno-hazard.frame>3 then seen[key]=nil;history[key]=nil
  elseif key==e*2+i and mem:read_u8(e)&1~=0 and mem:read_u8(e+4)==2 and mem:read_u16(e+0x24)>0 then
   local dx,dy=s16(mem:read_u16(e+8)-x),s16(mem:read_u16(e+12)-y)
   local old=history[key];history[key]={dx,dy,fno}
   if old and old[3]==fno-1 and math.abs(dx)<128 and math.abs(dy)<128 then
    local vx,vy=dx-old[1],dy-old[2]
    if math.abs(vx)+math.abs(vy)<25 then
     for a in pairs(hazard.shapes) do
      local ey,eh,ex,ew=mem:read_i16(a),mem:read_u16(a+2),mem:read_i16(a+4),mem:read_u16(a+6)
      if eh<128 and ew<128 then
       for t=1,best-1 do
        if within(dx+vx*t,dy+vy*t,xm,xw,ym,yw,ex,ew,ey,eh) then
         local blocks=false
         local g=guard[key]
         if g and fno-g[2]<=1 and mem:read_u8(g[1])&1~=0 then
          local pod=g[1]
          local px,py=s16(mem:read_u16(pod+8)-x),s16(mem:read_u16(pod+12)-y)
          local gy,gh,gx,gw=shape(pod)
          if gy then for k=0,t-1 do
           if within(dx+vx*k-px,dy+vy*k-py,gx,gw,gy,gh,ex,ew,ey,eh) then blocks=true;break end
          end end
         end
         if not blocks then best=t end
         break
        end
       end
      end
     end
    end
   end
  end
 end
 return best<5
end
local function render()
 result.points={}
 local dist={}
 for slot=0,buf.count-4,4 do
  local x,y,code,attr=buf:read(slot),buf:read(slot+1),buf:read(slot+2),buf:read(slot+3)
  if attr>=0xff00 then break end
  local pal=attr&31
  if attr&0xff00==0x1000 and code<0xc0 and (pal==1 or pal==3) then
   local i=(pal+1)//2;local p=players[i]
   if mem:read_u8(p)>0 and mem:read_u8(p+4)==2 then
    local b=pose(p)
    if b then
     local ym,yw,xm,xw=table.unpack(b)
     local cx=(x&511)-64+16+ym+yw/2;local cy=(y&511)-16+16+xm+xw/2
     if flip:read(0)~=0 then cx=scr.width-cx;cy=scr.height-cy end
     local ax=((mem:read_u16(p+12)-mem:read_u16(0xff82bc))&511)+ym+yw/2
     local ay=((mem:read_u16(p+8)-mem:read_u16(0xff82ba)-16)&511)+xm+xw/2
     if flip:read(0)~=0 then ax=scr.width-ax;ay=scr.height-ay end
     local err=math.abs(cx-ax)+math.abs(cy-ay)
     if cx>=0 and cx<scr.width and cy>=0 and cy<scr.height and err<=14 and (not dist[i] or err<dist[i]) then
      result.points[i]={cx,cy,slot};dist[i]=err
     end
    end
   end
  end
 end
 if opt.dot then for i,q in pairs(result.points) do draw(scr,q[1],q[2],i-1) end end
end
emu.register_frame_done(function()
 fno=fno+1
 pulse=0
 if opt.auto then
  for i,p in ipairs(players) do
   if imminent(i,p) then
    pulse=0x20<<(8*(i-1));result.automatic[i]=result.automatic[i]+1
    break -- the arcade engine starts one shared bomb animation per frame
   end
  end
 end
 render()
end,'frame')

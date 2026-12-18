-- Eco Fighters (World, CPS2): isolate the native hull hurtbox from the swivelling arm.
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'));local opt=require('json').parse(f:read('*a'));f:close()
local m=manager.machine;local c=m.devices[':maincpu'];local mem=c.spaces.program
local pc=c.state.CURPC or c.state.PC
local scr=m.screens[':screen'];local draw=dofile(dir..'/hitpoint_style.lua')
local buffer=emu.item(m.devices[':'].items['0/m_cps2_buffered_obj'])
local flip=emu.item(m.devices[':'].items['0/m_flip_screen_x'])
local p1,p2=0xff8702,0xff8cd2
local players={p1,p2}
local rep={taps={},points={},small={0,0},auto={0,0},bias={0,0},opt=opt}
_G.stg_ecofghtr=rep
local fno=0
-- Switch live hull geometry; leave the gun and other game objects untouched.
local geometry={-5,-2,13,5}
local tiny={1,0,1,1}
local function set_hull()
 for i,p in ipairs(players) do
  if mem:read_u8(p)==0x0e and mem:read_u16(p+4)==0x0200 then
   if mem:read_u16(p+0x16)==13 and mem:read_u16(p+0x18)==5 then
    for j,v in ipairs(tiny) do mem:write_i16(p+0x10+2*j,v) end
    rep.small[i]=rep.small[i]+1
   end
  end
 end
end
-- Pickups use the same actor but must still see the original interaction box.
if opt.small then
 for _,p in ipairs(players) do
  rep.taps[#rep.taps+1]=mem:install_read_tap(p+0x12,p+0x19,'Eco Fighters original pickup envelope',function(a,d,k)
   local t=pc.value
   if k~=0xffff or (t~=0x10cd0 and t~=0x10cde and t~=0x10cf2 and t~=0x10d00) then return end
   local call=mem:read_u32(c.state.A7.value&0xffffff)&0xffffff
   if call==0x10bd8 or call==0x10bec then return geometry[(a-p-0x12)//2+1]&0xffff end
  end)
 end
end
local dial={m.ioport.ports[':DIAL0'],m.ioport.ports[':DIAL1']}
local readpaddle=emu.item(m.devices[':'].items['0/m_readpaddle'])
local spinner=m.ioport.ports[':IN1']
local bias=rep.bias
local phys={nil,nil};local manual={0,0};local pulse={0,0}
local tracks={}
local function rect(a)
 local x=mem:read_i16(a+8)+mem:read_i16(a+0x12)
 local y=mem:read_i16(a+12)+mem:read_i16(a+0x14)
 return x,y,mem:read_u16(a+0x16),mem:read_u16(a+0x18)
end
local function sd(v,b)return ((v+b//2)%b)-b//2 end
local function threat(i,p)
 local ax,ay,aw,ah=rect(p)
 if opt.small then
  ax=mem:read_i16(p+8)+1;ay=mem:read_i16(p+12);aw,ah=1,1
 end
 local rx,ry=ax+aw/2,ay+ah/2
 local arm=p+0x200
 if mem:read_u8(arm)~=0x0e or mem:read_u8(p)~=0x0e or mem:read_u8(p+0x78)~=0
    or mem:read_u16(p+4)~=0x0200 then return 0 end
 local rad=math.sqrt((mem:read_i16(arm+8)-rx)^2+(mem:read_i16(arm+12)-ry)^2)
 local present=(mem:read_u8(p+0x5e)&0xff)
 local best,best_t=0,1e9
 for e=0xffb642,0xffc302,0x60 do
  if mem:read_u16(e)==0x8101 and mem:read_u16(e+2)==0x0b00 then
   local ex,ey,ew,eh=rect(e)
   local x,y=ex+ew/2-rx,ey+eh/2-ry
   local stamp=e*2+i
   local ring=tracks[stamp] or {};tracks[stamp]=ring
   local q=ring[(fno-6)%7];ring[fno%7]={fno,x,y}
   if q and q[1]==fno-6 and math.abs(x)<125 and math.abs(y)<125 then
    local vx,vy=(x-q[2])/6,(y-q[3])/6
    if math.abs(vx)<.4 then vx=0 end
    if math.abs(vy)<.4 then vy=0 end
    local endangered
    if math.abs(vx)+math.abs(vy)>.4 and math.abs(vx)+math.abs(vy)<20 then
     for t=1,30 do
      if math.abs(x+vx*t)<(aw+ew)/2 and math.abs(y+vy*t)<(ah+eh)/2 then endangered=t;break end
     end
    end
    if endangered then
     for t=2,endangered-2 do
      local tx,ty=x+vx*t,y+vy*t
      local length=math.sqrt(tx*tx+ty*ty)
      if math.abs(length-rad)<7 then
       local a=(64-math.atan(ty,tx)*128/math.pi)%256
       local turn=sd(a-present,256)
       if math.abs(turn)<= (t-1)*8 and endangered<best_t then
        best_t=endangered
        best=-math.floor(math.max(-8,math.min(8,turn))+.5)
        break
       end
      end
     end
    end
   end
  end
 end
 return best
end
if opt.auto then
 rep.taps[#rep.taps+1]=mem:install_read_tap(0x804000,0x804001,'Eco Fighters original spinner transport',function(a,d,k)
  if spinner:read()&0x10~=0 then return end
  for i=1,2 do
   local sh=(i-1)*8
   if k&(0xff<<sh)~=0 then
    if readpaddle:read(0)~=0 then
     local v=((d>>sh)+bias[i])&0xff
     d=d&~(0xff<<sh)|(v<<sh)
    elseif pulse[i]~=0 then
     local mask=0x20<<sh
     if pulse[i]>0 then d=d|mask else d=d&~mask end
    end
   end
  end
  return d
 end)
end
local function render()
 rep.points={}
 local marks={}
 for slot=0,buffer.count-4,4 do
  local x,y,code,attr=buffer:read(slot),buffer:read(slot+1),buffer:read(slot+2),buffer:read(slot+3)
  if y>=0x8000 or attr>=0xff00 then break end
  if code>=0xd2d8 and code<=0xd2f8 and attr&0xfffe==0x1000 then
   local i=(attr&1)+1
   local p=players[i]
   if mem:read_u16(p)&0xff00==0x0e00 and mem:read_u8(p+1)>0 and mem:read_u16(p+4)==0x0200 then
    local cx=(x&1023)-64+17.5
    local cy=(y&1023)-16+15.5
    if flip:read(0)~=0 then cx=scr.width-cx;cy=scr.height-cy end
    if cx>=0 and cx<scr.width and cy>=0 and cy<scr.height then
     marks[i]={cx,cy,slot}
    end
   end
  end
 end
 rep.points=marks
 for i,q in pairs(marks) do if opt.dot then draw(scr,q[1],q[2],i-1) end end
end
emu.register_frame_done(function()
 fno=fno+1
 if opt.small then set_hull() end
 if opt.auto and spinner:read()&0x10==0 then
  for i,p in ipairs(players) do
   local a=dial[i]:read()&4095
   if phys[i] and a~=phys[i] then manual[i]=fno end
   phys[i]=a
   local v=threat(i,p)
   if fno-manual[i]<=3 then v=0 end
   pulse[i]=v
   if v~=0 then bias[i]=(bias[i]+v)%256;rep.auto[i]=rep.auto[i]+1 end
  end
 end
 render()
end,'frame')


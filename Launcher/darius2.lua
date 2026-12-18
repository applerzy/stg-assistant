-- Darius II (Japan, triple screen). Preserve native attacks, pickups and ARM.
if _G.stg_darius2 then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(f:read('*a'));f:close()
local machine=manager.machine
local cpu,sub=machine.devices[':maincpu'],machine.devices[':sub']
local m,s=cpu.spaces.program,sub.spaces.program
local r,br=cpu.state,sub.state
local draw=dofile(folder..'/hitpoint_style.lua')
local players={0x2400d0,0x240504}
local taps,points,core={},{},{}
local busy=false
local frame=0
local function native(p)return {x=m:read_i16(p+0x14),y=m:read_i16(p+0x10)+18} end
local function active(i)return m:read_u16(i==1 and 0x240096 or 0x240098)~=0 and m:read_i16(players[i]+0x24)>=0 end
local function touch(pt,x,y,w,h)return pt.x+1>=x and pt.x-1<=x+w and pt.y+1>=y and pt.y-1<=y+h end
if opt.small then
 -- Replace only the unshielded player's bitmap marks, retaining the native grid for candidates.
 taps[#taps+1]=s:install_write_tap(0x244a60,0x245b5f,'Darius II core bitmap',function(a,d,mask)
  if busy then return end
  local pc=br.CURPC.value
  local i=(pc==0xd5a or pc==0xd5e) and 1 or (pc==0xe08 or pc==0xe0c) and 2
  if not i then return end
  busy=true
  local p=players[i]
  if s:read_u16(p+0x2a)~=0 then busy=false;return end
  if pc==0xd5e or pc==0xe0c then
   local pt=core[i] or native(p)
   for y=(pt.y-1)//8,(pt.y+1)//8 do for x=(pt.x-1)//8,(pt.x+1)//8 do
    s:write_u8(0x244a60+y*128+x,i==1 and 0x7f or 0xff)
   end end
  end
  busy=false
  -- Preserve the freshly painted core if it shares this native word.
  return s:read_u16(a)
 end)
 local kernels={[0x217a]={0,0},[0x21ae]={2,4},[0x21da]={4,2},[0x2202]={1,4},[0x2208]={1,4},[0x222e]={3,4},[0x225a]={4,4},[0x227c]={2,2},[0x2280]={2,2},[0x2286]={2,2},[0x228a]={2,2},[0x276a]={2,2},[0x276e]={2,2},[0x2774]={2,2},[0x2778]={2,2}}
 taps[#taps+1]=s:install_read_tap(0x244a60,0x245b5f,'Darius II precise bitmap contact',function(a,d,mask)
  if busy then return end
  local pc=br.CURPC.value;local size=kernels[pc]
  if not size then return end
  local cell=(pc==0x2286 or pc==0x228a or pc==0x2774 or pc==0x2778) and br.A2.value or br.A1.value
  if pc==0x2280 or pc==0x228a or pc==0x276e or pc==0x2778 then cell=cell+1 end
  local shift=cell&1==0 and 8 or 0;local id=(d>>shift)&255
  local i=id==0x7f and 1 or id==0xff and 2
  if not i then return end
  busy=true
  if s:read_u16(players[i]+0x2a)~=0 then busy=false;return end
  local w,h=size[1],size[2];local col,row=(cell-0x244a60)%128,(cell-0x244a60)//128
  if pc==0x217a then w=(br.D0.value&65535)+1;h=(br.D1.value&65535)+1 end
  if pc==0x217a or pc==0x21ae or pc==0x21da or pc==0x222e or pc==0x225a then
   col=col-(w-1-(br.D6.value&65535));row=row-(h-1-(br.D7.value&65535))
  elseif pc==0x2202 or pc==0x2208 then row=row-(3-(br.D7.value&65535))
  elseif pc==0x2280 or pc==0x276e or pc==0x2778 or pc==0x228a then col=col-1 end
  if pc==0x2286 or pc==0x228a or pc==0x2774 or pc==0x2778 then row=row-1 end
  local pt=core[i] or native(players[i])
  local hit=touch(pt,col*8,row*8,w*8-1,h*8-1)
  busy=false
  if not hit then return d&~(255<<shift) end
 end)
 -- Direct projectile and special-body rectangle routines share these player checks.
 for i,p in ipairs(players) do
  taps[#taps+1]=s:install_read_tap(p+0x24,p+0x25,'Darius II direct core contact',function(_,d)
   if busy or br.A4.value~=p or d==0x8000 then return end
   local pc=br.CURPC.value
   local packed=pc==0x1e9c or pc==0x1ede
   if not packed and pc~=0x2500 and pc~=0x254c and pc~=0x2614 and pc~=0x2678 then return end
   busy=true
   if s:read_u16(p+0x2a)~=0 then busy=false;return end
   local pt=core[i] or native(p)
   local x,y=((br.D0.value&65535)~32768)-32768,((br.D1.value&65535)~32768)-32768
   local w=packed and (br.D2.value>>16)&65535 or br.D4.value&65535
   local h=packed and br.D2.value&65535 or br.D5.value&65535
   local hit=touch(pt,x,y,w,h)
   if hit then
    local dx=packed and (s:read_u16(p+0x1c)~=0 and 4 or 8) or ((pc==0x2614 or pc==0x2678) and (s:read_u16(p+0x1c)~=0 and 5 or 9) or (s:read_u16(p+0x1c)~=0 and 10 or 14))
    br.D0.value=(s:read_u16(p+0x14)-dx)&65535
    br.D1.value=(s:read_u16(p+0x10)+12)&65535
   end
   busy=false
   if not hit then return 0x8000 end
  end)
 end
end
-- The native projectile bank is independent of ship, background and decoration objects.
local projectileActors={}
local saved
local function words(a)return {m:read_u16(a),m:read_u16(a+2),m:read_u16(a+4),m:read_u16(a+6)} end
local function put(a,w)for k,v in ipairs(w) do m:write_u16(a+(k-1)*2,v) end end
taps[#taps+1]=s:install_read_tap(0x241898,0x241cf7,'Darius II native hostile shot',function()
 if br.CURPC.value==0x25e8 then projectileActors[br.A0.value]=frame end
end)
taps[#taps+1]=s:install_write_tap(0x261738,0x26193f,'Darius II emitted enemy projectile',function(a,d)
 if busy or a&7~=6 or projectileActors[br.A0.value]~=frame then return end
 busy=true
 local slot=a-6
 local w=words(slot);w[4]=d
 local x=(w[1]-32)&1023;local y=(w[2]&511)-16
 local overlap=false
 for _,pt in pairs(points) do
  if math.abs(x+8-pt.x)<=32 and math.abs(y+8-pt.y)<=16 then overlap=true;break end
 end
 if overlap and w[3]&0x7fff~=0 then
  saved=saved or {}
  for at=0x260000,slot,8 do if not saved[at] then saved[at]=words(at) end end
  for at=slot,0x260008,-8 do put(at,words(at-8)) end
  put(0x260000,w)
  d=m:read_u16(a)
 end
 busy=false
 return d
end)
_G.stg_darius2={options=opt,taps=taps,points=points,core=core}
emu.register_frame_done(function()
 if saved then busy=true;for at,w in pairs(saved) do put(at,w) end;busy=false;saved=nil end
 projectileActors={}
 frame=frame+1
 for i,p in ipairs(players) do
  core[i]=native(p);points[i]=nil
  if active(i) then
   local pt=core[i];local x,y=pt.x-32,pt.y-16
   if x>=0 and x<864 and y>=0 and y<224 then
    points[i]={x=x,y=y}
    if opt.dot then for j,tag in ipairs({':lscreen',':mscreen',':rscreen'}) do
     local xx=x-(j-1)*288
     if xx>=-4 and xx<292 then draw(machine.screens[tag],xx,y,i-1) end
    end end
   end
  end
 end
end)

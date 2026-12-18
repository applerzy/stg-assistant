local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local draw=dofile(dir..'/hitpoint_style.lua')
local file=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local a=manager.machine
local c=a.devices[':maincpu']
local m,r=c.spaces.program,c.state
local scr=a.screens[':screen']
local taps,pending,buttons={},{},{}
_G.stg_shienryu={taps=taps,opt=opt}
for i,tag in ipairs({':PORTA',':PORTB'}) do
 local p=0x60bdb14+(i-1)*108
 local stock=0x60acb8e+i*2
 for _,v in pairs(a.ioport.ports[tag].fields) do if v.mask==2 then buttons[i]=v end end
 taps[#taps+1]=m:install_read_tap(p+0x18,p+0x23,'Shienryu damage bounds',function(o,d,k)
  if not opt.small then return end
  local pc=r.CURPC.value
  if pc==0x601af6e then return (m:read_i16(p+6)+4)&65535 end
  if pc==0x601af7c then return (m:read_i16(p+6))<<16 end
  if pc==0x601af84 or pc==0x601af8e then
   local x=m:read_i16(p+4)-(m:read_u16(p+2)>=4 and 1 or 0)
   if pc==0x601af84 then return (x-2)&65535 end
   return (x+2)<<16
  end
 end)
 taps[#taps+1]=m:install_write_tap(p+0x18,p+0x1b,'Shienryu lethal damage',function(o,d,k)
  if r.CURPC.value~=0x601afae or not opt.auto or m:read_u32(p+0x4c)~=0 then return end
  local n=m:read_u16(stock)
  if n>0 and (d>>16==0 or d&0x80000000~=0) then
   pending[i]=pending[i] or {n=n,t=0}
   return 0x10000
  end
 end)
 emu.register_frame_done(function()
  local e=pending[i]
  if e then
   e.t=e.t+1
   if m:read_u16(stock)==e.n-1 then pending[i]=nil;buttons[i]:clear_value()
   elseif e.t>=12 then buttons[i]:clear_value();pending[i]=nil;m:write_u16(p+0x18,0)
   else buttons[i]:set_value(e.t>=2 and 1 or 0) end
  end
 end)
end

-- VDP1 already links enemy rounds after the ships. Preserve native order.
-- Track player structs with 2-frame VDP1 pipeline sync so the dot never vanishes
-- when VDP1 command slots, palettes, or tile counts change mid-game.
local q={{},{}}
emu.register_frame_done(function()
 if not opt.dot then return end
 for i=1,2 do
  local d=q[i][1]
  q[i][1]=q[i][2]
  local p=0x60bdb14+(i-1)*108
  local act,bank,hp,inv=m:read_u16(p),m:read_u16(p+2),m:read_u16(p+0x18),m:read_u32(p+0x4c)
  if act==1 and bank<=6 and hp>0 and hp<16 and (inv&1)==0 then
   q[i][2]={m:read_i16(p+6)+2, m:read_i16(p+4)-(bank>=4 and 1 or 0)}
  else
   q[i][2]=nil
  end
  if d and d[1]>=0 and d[1]<320 and d[2]>=0 and d[2]<240 then
   draw(scr,d[1],d[2],i-1)
  end
 end
end)

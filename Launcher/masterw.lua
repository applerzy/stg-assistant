-- Master of Weapon: preserve native attacks and pickups; contract received harm.
if _G.stg_masterw then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]');local json=require('json')
local f=assert(io.open(os.getenv('STG_OPTIONS')));local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC
local p=0x201080;local taps,points={},{};local busy=false
local partners={[0x158be]='A6',[0x159da]='A4',[0x15bce]='A4'}
local function box()
 local shape=mem:read_u32(0x3260c+mem:read_u16(p+2)*4)
 local a,b,c,d=mem:read_i16(shape+2),mem:read_i16(shape+4),mem:read_i16(shape+6),mem:read_i16(shape+8)
 -- Both native ship forms draw about the object's (6,8) body anchor.
 return a,b,c,d,0,0
end
if opt.small then for a=0x201000,0x202cc0,0x20 do
 taps[#taps+1]=mem:install_read_tap(a+6,a+7,'Master of Weapon received core, preserving native pickup envelope',function(at)
  local reg=partners[pc.value];if busy or not reg or cpu.state.A0.value~=p or at~=cpu.state[reg].value+6 then return end;busy=true
  local other=cpu.state[reg].value;local kind=mem:read_u8(other+0x10);local a,b,c,d,cx,cy=box()
  if kind<0xf0 and kind~=0x30 then a,b,c,d=cx-1,cx+1,cy-1,cy+1 end
  local x,y=mem:read_i16(p+6)+0x8000,mem:read_i16(p+8)+0x8000
  for k,v in pairs({D0=x+a,D1=x+b,D3=y+c,D4=y+d}) do cpu.state[k].value=(cpu.state[k].value&0xffff0000)|(v&65535) end
  busy=false
 end)
end end
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local control=emu.item(assert(manager.machine.devices[':tc0180vcu'].items['0/m_video_control']))
local sprites=emu.item(assert(cpu.items['0/:tc0180vcu:spriteram']));local selected,undo={},{};local transaction=false
taps[#taps+1]=mem:install_write_tap(0x410000,0x41197f,'Master of Weapon native hostile projectile cell ownership',function(at,d)
 if (at-0x410000)%16~=0 or pc.value<0x8f18 or pc.value>0x8fa8 then return end
 local actor=cpu.state.A1.value-10
 if actor<0x201100 or actor>0x202cc0 then return end
 local shape=mem:read_u16(actor+2);local kind=mem:read_u8(actor+0x10)
 if shape>=0x500 and shape<0x600 and kind>=0xc0 and kind<0xf0 then selected[(at-0x410000)//16]=true end
end)
taps[#taps+1]=mem:install_read_tap(0x74,0x77,'Restore native display RAM before the first post-latch IRQ5 handler',function()
 for _,v in ipairs(undo) do sprites:write(v[1],v[2]) end;undo={};selected={};transaction=false
end)
emu.register_frame_done(function()
 if transaction then return end;transaction=true
 coroutine.wrap(function()
  local delay=screen:time_until_pos(240)-0.0000001
  if delay<=0 or not emu.wait(delay) then transaction=false;return end
  if not next(selected) then transaction=false;return end
  local native,order={},{}
  for i=0,407 do for j=0,7 do native[i*8+j]=sprites:read(i*8+j) end end
  for i=0,407 do if selected[i] then order[#order+1]=i end end
  for i=0,407 do if not selected[i] then order[#order+1]=i end end
  for dest,source in ipairs(order) do for j=0,7 do local at=(dest-1)*8+j;local v=native[source*8+j]
   if sprites:read(at)~=v then undo[#undo+1]={at,sprites:read(at)};sprites:write(at,v) end
  end end
 end)()
end)
_G.stg_masterw={options=opt,taps=taps,points=points,core=box}
emu.register_frame_done(function()
 points[1]=nil;points[2]=nil
 if mem:read_u8(p)&0x90==0x80 and mem:read_u16(0x20344a)==0 then
  local a,b,c,d,cx,cy=box();if not opt.small then cx,cy=math.floor((a+b)/2),math.floor((c+d)/2) end
  local x,y=mem:read_i16(p+6)+cx,mem:read_i16(p+8)+cy
  if control:read(0)&0x10~=0 then x,y=319-x,255-y end;y=y-16
  local player=mem:read_u16(0x20071e)~=0 and 1 or 0
  if x>=0 and x<screen.width and y>=0 and y<screen.height then points[player+1]={x=x,y=y};if opt.dot then draw(screen,x,y,player) end end
 end
end)

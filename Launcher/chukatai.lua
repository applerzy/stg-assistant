-- Chuka Taisen's second button fires purchased attacks; it is not a panic bomb.
if _G.stg_chukatai then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]');local json=require('json')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'r'));local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
if opt.small then for _,v in ipairs({{0x1c24,5},{0x1c28,10},{0x1d61,8},{0x1d65,3}}) do assert(mem:read_u8(v[1])==v[2],'Unexpected Chuka Taisen incoming geometry');mem:write_direct_u8(v[1],2) end end
local video=assert(manager.machine.devices[':spritegen']);local code=emu.item(assert(video.items['0/m_spritecode']));local ypos=emu.item(assert(video.items['0/m_spriteylow']));local ctrl=emu.item(assert(video.items['0/m_spritectrl']))
local state={options=opt,points={}};_G.stg_chukatai=state
local display;local scheduled=false
local function code_value(at)return display and display.code[at] or code:read(at) end
local function y_value(at)return display and display.y[at] or ypos:read(at) end
state.video={sorted=0,restored=0}
-- The first instruction of the native vblank handler pushes AF. Restore
-- after the hardware latch/EOF copy and before the handler updates sprites.
state.restore_tap=mem:install_write_tap(0xef00,0xefff,'Chuka Taisen restore display at native vblank entry',function()
 if cpu.state.CURPC.value~=0x69 or not display then return end
 local previous=display
 if previous.control&0x20~=0 then for at,v in pairs(previous.code) do code:write(at,v) end end
 for at,v in pairs(previous.y) do ypos:write(at,v) end
 display=nil;scheduled=false;state.video.restored=state.video.restored+1
end)
-- X1-001 draws foreground cells backwards. Move only the native hostile
-- projectile cells to the low indices, keeping every other cell in order.
emu.register_frame_done(function()
 if scheduled then return end;scheduled=true
 coroutine.wrap(function()
  local delay=screen:time_until_pos(240)-0.0000001;if delay<=0 or not emu.wait(delay) then scheduled=false;return end
  local selected={};local last=-1
  for n=0,9 do local p=0xe87a+n*16
   if mem:read_u8(p+9)~=0 then local first=mem:read_u16(p+1);for j=0,mem:read_u8(p+6)-1 do local at=first+j;if at<512 then selected[at]=true;last=math.max(last,at) end end end
  end
  if last<0 then scheduled=false;return end
  local c=ctrl:read(1);local bank=((c~((~c)<<1))&0x40)~=0 and 0x800 or 0
  local values,order={},{};display={code={},y={},control=c}
  for n=0,last do values[n]={code:read(bank+n),code:read(bank+0x200+n),ypos:read(n)};display.code[bank+n]=values[n][1];display.code[bank+0x200+n]=values[n][2];display.y[n]=values[n][3];if selected[n] then order[#order+1]=n end end
  for n=0,last do if not selected[n] then order[#order+1]=n end end
  for i,n in ipairs(order) do local at=i-1;code:write(bank+at,values[n][1]);code:write(bank+0x200+at,values[n][2]);ypos:write(at,values[n][3]) end
  state.video.sorted=state.video.sorted+1
 end)()
end)
if opt.small then state.core_tap=mem:install_read_tap(0xe259,0xe259,'Chuka Taisen incoming core vertical centre',function(at,d)
 local pc=cpu.state.CURPC.value;if pc==0x1c36 or pc==0x1d72 then return (d+4)&255 end
end) end
emu.register_frame_done(function()
 state.points[1]=nil
 if mem:read_u8(0xe26b)~=0 or mem:read_u8(0xe259)==0xf8 then return end
 local c=ctrl:read(1);local bank=((c~((~c)<<1))&0x40)~=0 and 0x800 or 0;local flip=ctrl:read(0)&0x40~=0
 local first=mem:read_u16(0xe257);local count=mem:read_u8(0xe25c);local x,y=0,0
 if count==0 then return end
 for n=0,count-1 do
  local sx=code_value(bank+0x200+first+n);sx=(sx&255)-(sx&256)
  local sy=y_value(first+n)&255;if flip then sy=272-sy end
  x=x+sx+8;y=y+256-((sy+(flip and -18 or 14))&255)-16+8
 end
 x=x/count;y=y/count+(opt.small and 0 or (flip and -4 or 4))
 if x>=0 and y>=0 and x<screen.width and y<screen.height then state.points[1]={x=x,y=y};if opt.dot then draw(screen,x,y,mem:read_u8(0xe20f)~=0 and 1 or 0) end end
end)

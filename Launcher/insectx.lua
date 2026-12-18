-- Insector X receives damage on the sub Z80, not the main game CPU.
if _G.stg_insectx then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]');local json=require('json')
local f=assert(io.open(os.getenv('STG_OPTIONS')));local opt=json.parse(f:read('*a'));f:close()
local main=manager.machine.devices[':maincpu'].spaces.program
local sub=manager.machine.devices[':sub'];local mem=sub.spaces.program;local pc=sub.state.CURPC
local items=manager.machine.devices[':spritegen'].items
local codes=emu.item(assert(items['0/m_spritecode']));local ys=emu.item(assert(items['0/m_spriteylow']));local ctrl=emu.item(assert(items['0/m_spritectrl']))
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local taps,points={},{};local latched,visible;local sampling=false
local function body()
 local c=ctrl:read(1);local bank=((c~(~c<<1))&0x40)~=0 and 0x800 or 0
 local flip=ctrl:read(0)&0x40~=0;local left,top=512,512
 for _,i in ipairs({65,66,67,68}) do
  local word=codes:read(bank+0x200+i);local x=(word&255)-(word&256)
  local raw=ys:read(i);local y
  if flip then y=raw-14 else y=256-((raw+14)&255)-16 end
  left=math.min(left,x);top=math.min(top,y)
 end
 return {x=left+16,y=top+16,flip=flip}
end
if opt.small then
 local xadjust={[0x126c]=-19,[0x1316]=-19,[0x1275]=-13,[0x131f]=-13,
  [0x162a]=-22,[0x1699]=-22,[0x171c]=-22,[0x1d6d]=-22,
  [0x1631]=-9,[0x16a2]=-9,[0x1725]=-9,[0x1d76]=-9}
 local yadjust={[0x122b]=-5,[0x12d5]=-5,[0x1236]=8,[0x12e0]=8,
  [0x164d]=-8,[0x16d5]=-8,[0x1758]=-8,[0x1da9]=-8,
  [0x1656]=10,[0x16e0]=10,[0x1763]=10,[0x1db4]=10}
 for _,a in ipairs({0xe021,0xe023}) do
  taps[#taps+1]=mem:install_read_tap(a,a,'Insector X received body centre',function(at,d)
   if not visible then return end;local h=pc.value
   if not xadjust[h] and not yadjust[h] then return end
   local x,y=visible.x,visible.y
   if not visible.flip then x,y=256-x,224-y end
   if at==0xe021 and xadjust[h] then return (x+xadjust[h])&255 elseif at==0xe023 and yadjust[h] then return (y+yadjust[h])&255 end
  end)
 end
end
_G.stg_insectx={options=opt,taps=taps,points=points,body=body,visible_core=function()return visible end}
emu.register_frame_done(function()
 visible=latched;points[1]=nil;points[2]=nil
 if not sampling then sampling=true;coroutine.wrap(function()
  local delay=screen:time_until_pos(240)-0.0000001
  if delay>0 and emu.wait(delay) then latched=body() end;sampling=false
 end)() end
 if main:read_u8(0xe01c)~=0 or main:read_u8(0xe01a)==255 and main:read_u8(0xe01b)==255 then return end
 local turn=main:read_u8(0xe1f1);if turn~=1 and turn~=2 then return end
 local p=turn-1
 local core=visible
 if not opt.small then
  local x,y=main:read_u8(0xe021)+16,main:read_u8(0xe023)-2
  if ctrl:read(0)&0x40==0 then x,y=256-x,224-y end
  core={x=x,y=y}
 end
 if core and core.x>=0 and core.x<256 and core.y>=0 and core.y<224 then
  points[p+1]={x=core.x,y=core.y};if opt.dot then draw(screen,core.x,core.y,p) end
 end
end)

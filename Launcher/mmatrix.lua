local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(file:read('*a'))
file:close()
local m=manager.machine
local cpu=m.devices[':maincpu']
local mem,code=cpu.spaces.program,cpu.spaces.opcodes
local draw=dofile(folder..'/hitpoint_style.lua')
local scr=m.screens[':screen']
local taps={}
_G.stg_mmatrix={taps=taps}
local function hook(a,b,fn)
 taps[#taps+1]=code:install_read_tap(a,b,'Mars Matrix',fn)
end
if opt.small then
 -- SUBQ #1 on X and original SUBQ #4 on Y with 3x3 size:
 -- X in [x-1,x+2), Y in [y-4,y-1), centred at (x, y-3) -> 3px lower on screen.
 local patch={[0x11edf4]=0x5340,[0x11edf8]=0x7403,[0x11edfa]=0x7603,
  [0x11ee10]=0xffff,[0x11ee18]=3,[0x11ee1c]=3}
 hook(0x11edf4,0x11ee1d,function(a) return patch[a] end)
end
if opt.auto then
 local trigger
 hook(0x11e9e2,0x11e9e3,function()
  local p=cpu.state.A6.value
  if mem:read_i16(p+0x52)<0 and mem:read_u16(p+0x7e)==0x4000
     and mem:read_u16(p+0x8a)==0 and mem:read_u16(p+0x84)==0 then
   mem:write_u16(p+0x52,1)
   trigger=p
  end
 end)
 -- Branch to the native charged-button path. The game owns drain and release.
 hook(0x11eb18,0x11eb19,function()
  if trigger==cpu.state.A6.value then trigger=nil;return 0x601e end
 end)
end
-- The original CPS2 object list puts hostile shots above the ships.
if opt.dot then
 -- Match the ship's display-list entry to the actual CPS2 transfer. During
 -- entry, two game updates can straddle the same video frame.
 local pending,history,slot,yoff={},{ {},{},{} },1,opt.small and 3 or 0
 hook(0x11eff8,0x11eff9,function()
  local p=cpu.state.A6.value
  if mem:read_u16(p+0x8a)~=0 then return end
  local id=mem:read_u16(p+8)&3
  pending[cpu.state.A1.value+4]={id=id,tile=cpu.state.D1.value>>16,
   x=mem:read_i16(p+18),y=224-mem:read_i16(p+22)+yoff}
 end)
 for _,base in ipairs({0x700000,0x708000}) do
  taps[#taps+1]=mem:install_write_tap(base,base+0x1fff,'Mars Matrix OBJ',function(a,v)
   if a%8~=4 then return end
   local src=cpu.state.A3.value
   local pos=pending[src]
   if pos and pos.tile==v then
    history[slot][pos.id]=pos
    pending[src]=nil
   end
  end)
 end
 emu.register_frame_done(function()
  slot=slot%3+1
  for id,pos in pairs(history[slot]) do
   if pos.x>=0 and pos.x<384 and pos.y>=0 and pos.y<224 then draw(scr,pos.x,pos.y,id-1) end
   history[slot][id]=nil
  end
 end)
end

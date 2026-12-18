-- Xevious (Namco 1982): shrink the two original hostile-contact windows.
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'));local opt=require('json').parse(f:read('*a'));f:close()
local m=manager.machine;local c=m.devices[':maincpu'];local mem=c.spaces.program
local scr=m.screens[':screen'];local draw=dofile(dir..'/hitpoint_style.lua')
local report={patched=0,opt=opt,taps={}};local pc=c.state.CURPC or c.state.PC
_G.stg_xevious=report
if opt.small then
 -- Only the normal hostile shot and enemy-body contact subroutines.
 -- The fixed-point half-X comparison rounds down as on the original Z80.
 local edits={
  {0x1682,0x08,0x01},{0x1684,0x10,0x02},{0x168f,0x04,0x01},{0x1691,0x08,0x02},
  {0x16a7,0x1c,0x09},{0x16a9,0x28,0x02},{0x16b4,0x08,0x01},{0x16b6,0x10,0x02},
 }
 for _,p in ipairs(edits) do assert(mem:read_direct_u8(p[1])==p[2],'Xevious version mismatch') end
 local at={}
 for _,p in ipairs(edits) do at[p[1]]=p[3] end
 report.taps[1]=mem:install_read_tap(0x1682,0x16b6,'Xevious exact active Z80 collision operands',function(a,d,k)
  if at[a] and pc.value==a-1 then
   report.patched=report.patched+1
   return at[a]
  end
 end)
end
local function point()
 report.point=nil
 -- Slot 0x46 is the Solvalou. The ground reticle lives in slot 0x44.
 if mem:read_u8(0xa7c6)~=0x50 or mem:read_u8(0xa7c7)&0x7f~=1 then return end
 if mem:read_u8(0x8028)~=0 or mem:read_u8(0x8044)~=0 or mem:read_u8(0x7946)~=2 then return end
 local x=mem:read_u8(0x87c7)-40+0x100*(mem:read_u8(0x97c7)&1)+8
 local y=223-mem:read_u8(0x87c6)+8
 if x<0 or x>=scr.width or y<0 or y>=scr.height then return end
 local player=mem:read_u8(0x8021)&1
 report.point={x,y,player+1}
 if opt.dot then draw(scr,x,y,player) end
end
emu.register_frame_done(point,'frame')


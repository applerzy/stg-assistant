-- Cyvern (Japan): native SH-2 collision, SKNS sprite projection and B input.
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local f=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(f:read('*a'));f:close()
local m=manager.machine;local c=m.devices[':maincpu'];local mem=c.spaces.program
local pc=c.state.CURPC or c.state.PC
local scr=m.screens[':screen'];local draw=dofile(dir..'/hitpoint_style.lua')
local players={0x6000100,0x6000200}
local stock={0x604d507,0x604d54f}
local lives={0x604d50b,0x604d553}
local buttons={}
for _,o in pairs(m.ioport.ports[':400000'].fields) do
 if o.mask==0x20000000 then buttons[1]=o elseif o.mask==0x00200000 then buttons[2]=o end
end
local report={taps={},pending={},points={},raw={},small={0,0},attempts={0,0},used={0,0},failed={0,0},opt=opt}
_G.stg_cyvern=report
local function who()
 local p=c.state.R2.value
 if p==players[1] then return 1 elseif p==players[2] then return 2 end
end
local frame=0
local testpcs={[0x40582d6]=0,[0x40582fa]=4,[0x40583c2]=0,[0x40583f6]=4}
if opt.small then
 report.taps[#report.taps+1]=mem:install_read_tap(0x40dc000,0x41fffff,'Cyvern original receiver core',function(a,d,mask)
  local i=who()
  local off=testpcs[pc.value]
  if not opt.small or not i or not off or a~=c.state.R14.value+off or mask~=0xffffffff then return end
  report.small[i]=report.small[i]+1
  return (d&0xffff0000)|1
 end)
end
if opt.auto then for i,p in ipairs(players) do
 report.taps[#report.taps+1]=mem:install_write_tap(p+12,p+15,'Cyvern graze-conditioned real B input',function(a,d,mask)
  if not opt.auto or pc.value~=0x4058322 or who()~=i or mask~=0x00ff0000 then return end
  local flags=(d>>16)&0xff
  if flags==0 then return end
  local q=report.pending[i]
  if q then q.flags=q.flags|flags return d&~0xff0000 end
  if mem:read_u8(stock[i])==0 or mem:read_u32(p+24)~=0 or mem:read_u32(0x604d3a4)~=0 or mem:read_u32(0x6053f30)~=0 then return end
  report.pending[i]={frame=frame,stock=mem:read_u8(stock[i]),life=mem:read_u8(lives[i]),flags=flags}
  report.attempts[i]=report.attempts[i]+1
  buttons[i]:set_value(1)
  return d&~0xff0000
 end)
end end
local function signed(n,m)
 n=n&(m*2-1)
 if n>=m then n=n-m*2 end
 return n
end
local last={}
-- Player render emits an intact body or splits it into wing tiles and this central strip.
local body_center={[0x12000000]={24,16},[0x20000000]={8,16},[0x30000000]={8,32}}
local function native_sprite(i,p)
 if mem:read_u32(p+16)==0 then return end
 local pref_x=mem:read_i32(p+0x70)/65536+8
 local pref_y=mem:read_i32(p+0x74)/65536
 local xs=signed(mem:read_u32(0x2100010),16384)/64
 local ys=(signed(mem:read_u32(0x2100008),16384)+2)/64
 local flags=mem:read_u32(0x2100004)
 local px,py,best=nil,nil,100
 for s=0x2000000,0x2003ff0,16 do
  local a=mem:read_u32(s)
  local pal=(a&0x3f)
  local center=body_center[a&0xff00e000]
  if center and pal>=10+2*i and pal<=11+2*i then
   local x=signed(mem:read_u32(s+8),32768)/64+center[1]+xs
   local y=signed(mem:read_u32(s+12),32768)/64+center[2]+ys
   local d=(x-pref_x)^2+(y-ys-pref_y)^2
   if d<best then
    best=d
    px=flags&2~=0 and scr.width-x or x
    py=flags&1~=0 and scr.height-y or y
   end
  end
 end
 if px and px>=0 and px<scr.width and py>=0 and py<scr.height then return {px,py} end
end
emu.register_frame_done(function()
 frame=frame+1
 for i,p in ipairs(players) do
  local q=report.pending[i]
  if q then
   if mem:read_u8(stock[i])<q.stock and mem:read_u8(lives[i])==q.life then
    buttons[i]:clear_value()
    report.pending[i]=nil
    report.used[i]=report.used[i]+1
   elseif frame>=q.frame+5 or mem:read_u8(lives[i])~=q.life then
    buttons[i]:clear_value()
    report.pending[i]=nil
    if mem:read_u8(lives[i])==q.life then mem:write_u8(p+13,mem:read_u8(p+13)|q.flags) end
    report.failed[i]=report.failed[i]+1
   end
  end
  local pos=native_sprite(i,p)
  report.raw[i]=pos
  report.points[i]=last[i]
  if opt.dot and last[i] then draw(scr,last[i][1],last[i][2],i-1) end
  last[i]=pos
 end
end,'frame')

-- Galmedes original Japanese set.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(assert(os.getenv('STG_OPTIONS')),'rb'))
local opt=require('json').parse(file:read('*a'));file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local pc=cpu.state.CURPC or cpu.state.PC
local mem=cpu.spaces.program
local screen=machine.screens[':screen']
local video=emu.item(machine.devices[':pc090oj'].items['0/m_ram_buffered'])
local draw=dofile(folder..'/hitpoint_style.lua')
local players={0x101c84,0x101cb8}
local points,marks,taps={},{},{}
local stats={layer=0}
_G.stg_galmedes={points=points,stats=stats,taps=taps}
local core_x=13

if opt.small then
 local function replace(at,before,after)
  assert(mem:read_u16(at)==before,'Unexpected Galmedes received collision operand')
  mem:write_direct_u16(at,after)
 end
 -- Enemy bodies, native projectiles, and the boss attachment contact.
 -- Each caller supplies the lower edge and total size to $889c4.
 for _,at in ipairs({0x888ce,0x88920,0x89dd6,0x89e28,0x8f68c}) do
  replace(at+2,0x5746,0x5546)
  replace(at+6,0x0010,0x0004)
  replace(at+8,0x0006,0x0004)
 end
 local body_x={[0x888c6]=true,[0x88918]=true,[0x89dce]=true,[0x89e20]=true,[0x8f684]=true}
 for _,body in ipairs(players) do
  taps[#taps+1]=mem:install_read_tap(body+0xe,body+0xf,'Galmedes fuselage centre',function(_,v,mask)
   if mask==0xffff and body_x[pc.value] and cpu.state.A1.value==body then return (v+core_x-10)&0xffff end
  end)
 end
end

local function signed(value)
 value=value&511
 return value>320 and value-512 or value
end
local function coords(n,flipped)
 local x,y=signed(video:read(n*4+3)),signed(video:read(n*4+1))
 if flipped then x,y=304-x,240-y end
 return x,y+8
end
local undo={}
emu.register_frame_done(function()
 for n,v in pairs(undo) do video:write(n,v) end
 undo={}
 for i=1,2 do
  points[i]=marks[i]
  local p=points[i]
  if p and opt.dot then draw(screen,p.x,p.y-16,i-1) end
 end
 marks={}
 if not opt.dot and opt.layer==false then return end
 coroutine.wrap(function()
  local delay=screen:time_until_pos(16)-0.0000001
  if delay<=0 or not emu.wait(delay) then return end
  local flipped=mem:read_u16(0xd01bfe)&1==0
  local bodies={}
  for id,p in ipairs(players) do
   local state=mem:read_u8(p)
   if state>=0xc and state<=0x20 then
    local ref=mem:read_u32(p+8)
    local first=mem:read_u16(ref+2)//8
    if first<253 and video:read(first*4+2)&0x1fff~=0 then
     local x0,y0=coords(first,flipped)
     local dx=opt.small and core_x or 16
     local x,y=flipped and x0+15-dx or x0+dx,flipped and y0-1 or y0+16
     if x>=0 and x<320 and y>=16 and y<256 then marks[id]={x=x,y=y} end
     for i=first,first+3 do
      if video:read(i*4+2)&0x1fff~=0 then
       local sx,sy=coords(i,flipped)
       bodies[#bodies+1]={slot=i,x=sx,y=sy}
      end
     end
    end
   end
  end
  if opt.layer==false or #bodies==0 then return end
  local front,seen={},{}
  local first,last=256,-1
  for a=0x101514,0x101514+24*0x4c,0x4c do
   if mem:read_u8(a)==2 and mem:read_u16(a+0x18)~=2 then
    local ref=mem:read_u32(a+4)
    local start=mem:read_u16(ref+2)//8
    local count=math.min(mem:read_u16(ref),256-start)
    for i=start,start+count-1 do
     if i<256 and not seen[i] and video:read(i*4+2)&0x1fff~=0 then
      local x,y=coords(i,flipped)
      for _,body in ipairs(bodies) do
       if i>body.slot and math.abs(x-body.x)<16 and math.abs(y-body.y)<16 then
        front[#front+1]=i;seen[i]=true
        first=math.min(first,body.slot);last=math.max(last,i)
        break
       end
      end
     end
    end
   end
  end
  if last<first then return end
  table.sort(front)
  for n=first,last do if not seen[n] then front[#front+1]=n end end
  local original={}
  for n=first*4,last*4+3 do original[n]=video:read(n) end
  for i,src in ipairs(front) do
   local dest=first+i-1
   if src~=dest then
    for word=0,3 do
     local n=dest*4+word
     local value=original[src*4+word]
     if original[n]~=value then undo[n]=original[n];video:write(n,value) end
    end
   end
  end
  stats.layer=stats.layer+1
 end)()
end)

-- Mission Craft 2.7. The three craft share the same hostile intersection
-- routine and use separate stock-consuming native bomb handlers.
if _G.stg_misncrft then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local file=assert(io.open(os.getenv('STG_OPTIONS'),'rb'))
local opt=require('json').parse(file:read('*a'))
file:close()
local machine=manager.machine
local cpu=machine.devices[':maincpu']
local mem,reg=cpu.spaces.program,cpu.state
local legacy=reg.L16~=nil
local function lr(i)
 if legacy then i=((reg.SR.value>>25)+i)&63 end
 return reg['L'..i]
end
local screen=machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local pointer={0x8fdc4,0x8fdc8}
local stock={0x8fdf4,0x8fdf8}
local live,installed,points,core,pending,guard={},{},{},{},{},{}
local projected={}
local frame=0
local busy,flipped=false,false
local taps={}
local craft={[0x22204]=1,[0x23270]=2,[0x24a20]=3}
local received={
 [0x1d694]=true,[0x1d6ee]=true,[0x2c4d6]=true,[0x2c522]=true,
 [0x2cad6]=true,[0x2cb30]=true,[0x2d0e4]=true,
}
local damage={
 [0x1d6b8]=true,[0x1d712]=true,[0x2c4ec]=true,[0x2c538]=true,
 [0x2cafa]=true,[0x2cb54]=true,[0x2d106]=true,
}
local edges={[0x22434]=9,[0x234ca]=8,[0x24c34]=8}
local debits={[0x22480]=true,[0x234f0]=true,[0x24c5a]=true}
local bounds={[0x3c]={'x',-1},[0x40]={'y',-1},[0x44]={'x',1},[0x48]={'y',1}}

local function read(a,b,label,fn)
 taps[#taps+1]=mem:install_read_tap(a,b,label,fn)
end

local function body(p)
 return {x=mem:read_i32(p+0x24),y=mem:read_i32(p+0x28)}
end

local function install(p)
 if installed[p] then return end
 installed[p]=true
 if opt.small or opt.auto then
  read(p+0x3c,p+0x49,'Mission Craft received-hit bounds',function(a,d)
   if busy or not received[lr(2).value] then return end
   local pc=reg.CURPC.value
   if pc<0x2fcec or pc>0x2fd16 then return end
   local i=live[1]==p and 1 or live[2]==p and 2
   if not i then return end
   local b=bounds[(a-p)&~3]
   local defending=guard[i] and guard[i].p==p and frame<guard[i].until_frame
   if not b or not defending and not opt.small then return end
   local pos=core[i]
   if not pos then return end
   local value=defending and (b[2]<0 and 0x3000 or 0x3001) or pos[b[1]]+b[2]
   return (a&2==0 and value>>16 or value)&65535
  end)
 end
 if opt.auto then
  taps[#taps+1]=mem:install_write_tap(p+0x78,p+0x79,'Mission Craft real hostile impact',function()
   if busy or not damage[reg.CURPC.value] then return end
   local i=live[1]==p and 1 or live[2]==p and 2
   if not i or pending[i] then return end
   busy=true
   local n=mem:read_i32(stock[i])
   if n>0 and mem:read_i32(p+0x54)>299 and mem:read_i16(p+0x70)>0 then
    pending[i]={p=p,bombs=n,hp=mem:read_i16(p+0x70),shield=mem:read_i16(p+0x78),frame=frame}
   end
   busy=false
  end)
 end
end

if opt.auto then
 read(0xef1c,0xef1f,'Mission Craft native bomb edge',function(a,d)
  if busy then return end
  local key=edges[reg.CURPC.value]
  if not key or a~=0xef1e then return end
  local p=lr(0).value
  local i=live[1]==p and 1 or live[2]==p and 2
  local hit=i and pending[i]
  if not hit or hit.p~=p or hit.attempted then return end
  lr(key).value=lr(key).value|0x20
  hit.attempted=true
  return d|0x20
 end)
 for i,a in ipairs(stock) do
  taps[#taps+1]=mem:install_write_tap(a+2,a+3,'Mission Craft verified native bomb debit',function(_,d)
   local hit=pending[i]
   if busy or not hit or not hit.attempted or not debits[reg.CURPC.value] or d~=hit.bombs-1 then return end
   pending[i]=nil
   busy=true
   if mem:read_u32(pointer[i])==hit.p then
    mem:write_u16(hit.p+0x70,hit.hp&65535)
    mem:write_u16(hit.p+0x78,hit.shield&65535)
    guard[i]={p=hit.p,until_frame=frame+30}
   end
   busy=false
  end)
 end
end

if cpu.spaces.io then
 taps[#taps+1]=cpu.spaces.io:install_write_tap(0x40,0x41,'Mission Craft native display flip',function(_,d)
  flipped=d&1~=0
 end)
end
_G.stg_misncrft={options=opt,taps=taps,points=points,core=core,pending=pending,guard=guard,live=live}
emu.register_frame_done(function()
 frame=frame+1
 for i,a in ipairs(pointer) do
  local p=mem:read_u32(a)
  live[i]=nil
  points[i]=nil
  core[i]=nil
  local previous=projected[i]
  projected[i]=nil
  if p>=0x160000 and p<0x172900 then
   local code=mem:read_u32(p+0xc)
   if craft[code] then
    live[i]=p
    install(p)
    local pos=body(p)
    projected[i]={p=p,x=pos.x,y=pos.y,flipped=flipped}
    if previous and previous.p==p then
     core[i]=previous
     local x,y=previous.y,240-previous.x
     if previous.flipped then x,y=320-x,236-y end
     if x>=0 and x<320 and y>=0 and y<236 then
      points[i]={x=x,y=y}
      if opt.dot then draw(screen,x,y,i-1) end
     end
    end
   end
  end
  if pending[i] and (frame-pending[i].frame>=2 or pending[i].p~=live[i]) then pending[i]=nil end
  if guard[i] and (frame>=guard[i].until_frame or guard[i].p~=live[i]) then guard[i]=nil end
 end
end)


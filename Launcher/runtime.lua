-- Applies launch-time options without using the Cheat plugin.
local json=require('json')
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local function read(path) local f=assert(io.open(path,'rb'));local s=f:read('*a');f:close();return json.parse(s) end
local opt=read(assert(os.getenv('STG_OPTIONS'),'Missing session options'))
local game=emu.romname()
local cfg=assert(read(folder..'/runtime.json')[game],game)
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program
local screen=manager.machine.screens[':screen']
local draw=dofile(folder..'/hitpoint_style.lua')
local neo_points={}
local state={auto=false,small=false,dot=false};local originals={};local dirty={};local writing=false
local function patch(blocks)
 for _,b in ipairs(blocks) do for i=1,#b.data,2 do mem:write_direct_u8(b.address+(i-1)//2,tonumber(b.data:sub(i,i+1),16)) end end
end
local function player(node)
 local x=mem:read_u32(node)
 for i=0,1 do if x==cfg.base+i*cfg.stride+(cfg.pos or 0) then return i end end
end
local function node_geometry(a,on)
 local old=originals[a];if not old or player(a)==nil then return end
 local ix,iy=on and math.floor(old.w/3) or 0,on and math.floor(old.h/3) or 0
 writing=true
 mem:write_u16(a+8,old.x+ix);mem:write_u16(a+10,old.y+iy)
 mem:write_u16(a+12,old.w-ix*2);mem:write_u16(a+14,old.h-iy*2)
 writing=false
end
if cfg.kind=='sh2' and opt.control then
 local size=cfg.node_size;local length=game=='s1945ii' and 0x1000 or size*cfg.node_count
 _G.stg_node_tap=mem:install_write_tap(cfg.pool,cfg.pool+length-1,'STG player rectangles',function(a,d,mask)
  if writing then return end
  local node=cfg.pool+((a-cfg.pool)//size)*size;local offset=a-node
  if offset==0 then originals[node]=nil end
  if game=='s1945ii' then dirty[node]=true;return end
  if player(node)==nil then return end
  local pc=cpu.state.PC.value
  local primary=offset==12 and (mask&0xffff)~=0 and pc>=cfg.factory-0x40 and pc<cfg.factory+12
  if primary then
   local height=d&0xffff
   originals[node]={x=mem:read_i16(node+8),y=mem:read_i16(node+10),w=mem:read_u16(node+12),h=height}
   if state.small then
    node_geometry(node,true)
    return (d&0xffff0000)|(height-2*math.floor(height/3))
   end
  end
 end)
end
local function small(on)
 if cfg.kind=='sh2' then
  for a in pairs(originals) do node_geometry(a,on) end
 else patch(on and cfg.small_on or cfg.small_off) end
 if game=='s1945ii' then
  for a=cfg.pool,cfg.pool+0x1000-28,28 do
   if player(a)~=nil and mem:read_u16(a+16)==2 then
    if not originals[a] then originals[a]={x=mem:read_i16(a+8),y=mem:read_i16(a+10),w=mem:read_u16(a+12),h=mem:read_u16(a+14)} end
    node_geometry(a,on)
   end
  end
 elseif cfg.cache then
  for i=0,1 do
   local p=cfg.base+i*cfg.stride;local choice=mem:read_u16(p+cfg.char)
   local shape=cfg.rectangles[choice+1]
   if shape then local at=p+cfg.cache
    for _,rect in ipairs(shape[on and 'after' or 'before']) do for _,value in ipairs(rect) do mem:write_u16(at,value);at=at+2 end end
   end
  end
 end
end
local function enable(name,on)
 state[name]=on
 if name=='auto' then patch(on and cfg.auto_on or cfg.auto_off)
 elseif name=='small' then small(on) end
end
if opt.control then
 for _,key in ipairs({'auto','small','dot'}) do enable(key,opt[key]) end
else state.small=opt.small;state.dot=opt.dot end
_G.stg_runtime={state=state,config=cfg,nodes=originals,neo_points=neo_points,set=enable}
if cfg.kind=='neo' then
 -- The game clears its collision list before drawing; capture its real centres
 -- while the native collision routine reads the list count.
 _G.stg_neo_tap=mem:install_read_tap(cfg.base+10,cfg.base+11,'STG player centres',function(a,data,mask)
  local count=data&0xffff;local first=mem:read_u32(cfg.base)
  if count<2 or count>32 then return end
  for j=0,count-2 do local r=first+j*12;local obj=mem:read_u32(r)
   if obj>=0x101d00 and obj<0x10e000 then
    local control=mem:read_u32(obj+0x96);local i=control==0x1000b2 and 0 or control==0x10010e and 1
    if i then
     local x=(mem:read_u16(r+4)+mem:read_u16(r+8))/2
     local y=(mem:read_u16(r+6)+mem:read_u16(r+10))/2
     neo_points[i]={object=obj,x=x-mem:read_u16(obj+0x7a),y=y-mem:read_u16(obj+0x7c)}
    end
   end
  end
 end)
end
local function point(x,y,index)
 if x<0 or y<0 or x>screen.width or y>screen.height then return end
 draw(screen,x,y,index)
end
emu.register_frame_done(function()
 if opt.control and game=='s1945ii' then
  for a in pairs(dirty) do
   if player(a)~=nil and mem:read_u16(a+16)==2 then
    originals[a]={x=mem:read_i16(a+8),y=mem:read_i16(a+10),w=mem:read_u16(a+12),h=mem:read_u16(a+14)}
    if state.small then node_geometry(a,true) end
   end
   dirty[a]=nil
  end
 end
 -- SH-2 games copy their program from ROM to RAM during startup.
 if opt.control and cfg.kind=='sh2' then
  for _,blocks in ipairs({state.auto and cfg.auto_on or cfg.auto_off}) do
   for _,b in ipairs(blocks) do
    if b.address>=0x6000000 and mem:read_u8(b.address)~=tonumber(b.data:sub(1,2),16) then patch({b}) end
   end
  end
 end
 if not state.dot then return end
 if cfg.kind=='aero' then
  for i=0,1 do local p=cfg.base+i*cfg.stride
   if (mem:read_u8(p)&0x60)==0x40 then
    local x=((mem:read_u16(p+0x50)~0x8000)+(mem:read_u16(p+0x54)~0x8000))/2
    local y=((mem:read_u16(p+0x52)~0x8000)+(mem:read_u16(p+0x56)~0x8000))/2
    point(y,x,i)
   end
  end
 elseif cfg.kind=='68k' then
  for i=0,1 do local p=cfg.base+i*cfg.stride;local r=p+cfg.rect
   local x=(mem:read_i16(r)+mem:read_i16(r+4))/2;local y=(mem:read_i16(r+2)+mem:read_i16(r+6))/2
   point(y,x,i)
  end
 elseif cfg.kind=='sh2' then
  local bounds={}
  for a in pairs(originals) do local i=player(a)
   if i then
    local x,y=mem:read_i16(a+8),mem:read_i16(a+10)
    local right,bottom=x+mem:read_u16(a+12),y+mem:read_u16(a+14)
    local r=bounds[i]
    if r then r[1]=math.min(r[1],x);r[2]=math.min(r[2],y);r[3]=math.max(r[3],right);r[4]=math.max(r[4],bottom)
    else bounds[i]={x,y,right,bottom} end
   end
  end
  for i,r in pairs(bounds) do local pos=cfg.base+i*cfg.stride+cfg.pos
   point(mem:read_i16(pos+4)+(r[2]+r[4])/2,mem:read_i16(pos)+(r[1]+r[3])/2,i)
  end
 elseif cfg.kind=='neo' then
  for i,p in pairs(neo_points) do
   if mem:read_u32(p.object+0x20)==0x122fa then
    point((mem:read_u16(p.object+0x7c)+p.y)/64,(mem:read_u16(p.object+0x7a)+p.x)/64-16,i)
   end
  end
 end
end)

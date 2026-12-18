-- Metal Black already uses the player's native point for received collision.
-- Only a full-energy native beam performs the required screen clear.
if _G.stg_metalb then return end
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local json=require('json');local f=assert(io.open(os.getenv('STG_OPTIONS')));local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu'];local mem=cpu.spaces.program;local pc=cpu.state.CURPC
local screen=manager.machine.screens[':screen'];local draw=dofile(folder..'/hitpoint_style.lua')
local players={0x104fc2,0x105042};local buttons={};local taps,pending,failed_hit,points={},{},{},{}
local frame=0;local busy=false;local replaying={};local stats={requests={0,0},accepted={0,0},failed={0,0}}
local bullets,queue_owners,priority_taps={},{},{};local queue_base=0x103814
for i=1,2 do for _,field in pairs(manager.machine.ioport.ports[i==1 and ':IN0' or ':IN1'].fields) do if field.mask==32 then buttons[i]=field end end;assert(buttons[i],'Metal Black native beam input missing') end
local harmful={[0x359e6]=true,[0x359f6]=true,[0x35a06]=true,[0x35a16]=true,[0x35a22]=true}
for i,p in ipairs(players) do
 taps[#taps+1]=mem:install_read_tap(p+0x24,p+0x27,'Metal Black full-energy native defence',function(at,d)
  if busy or not harmful[pc.value] or cpu.state.A4.value~=p then return end
  busy=true
  local result
  if failed_hit[i] then
   local hit=failed_hit[i];result=at==p+0x24 and hit>>16 or hit&0xffff;replaying[i]=true
   if at==p+0x26 then failed_hit[i]=nil end
  end
  busy=false;return result
 end)
end
-- Intercept the common native fatal return, including special contacts that
-- don't publish a hit pointer in +24. Resource and native beam checks stay intact.
assert(mem:read_u16(0x35a3c)==0x303c and mem:read_u16(0x35a3e)==0xffff,'Unexpected Metal Black fatal return')
mem:write_direct_u16(0x35a3c,0x302c);mem:write_direct_u16(0x35a3e,0x0020)
for _,p in ipairs(players) do taps[#taps+1]=mem:install_read_tap(p+0x20,p+0x21,'Metal Black complete native lethal-contact entry',function(at,d)
 if busy or pc.value~=0x35a3c then return end
 local p=cpu.state.A4.value;local i=p==players[1] and 1 or p==players[2] and 2 or nil;if not i then return end
 if replaying[i] then replaying[i]=nil;return 0xffff end
 busy=true;local result=0xffff
 if pending[i] and frame<pending[i].deadline then result=0
 elseif opt.auto and mem:read_u16(p+0x40)>=0x2800 then
  local hit=mem:read_u32(p+0x24);pending[i]={energy=mem:read_u16(p+0x40),hit=hit~=0 and hit or 1,deadline=frame+4}
  buttons[i]:set_value(1);stats.requests[i]=stats.requests[i]+1;result=0
 end
 busy=false;return result
end) end
-- Only the native hostile projectile lists are promoted. Actor/background
-- records keep their original relative order, including the player records.
taps[#taps+1]=mem:install_read_tap(0x104aa0,0x104aa1,'Metal Black projectile display order',function(at,d)
 if busy then return end
 if pc.value==0x2624 then
  busy=true
  local other,move=false,false
  for index=0,d-1 do if bullets[queue_owners[index]] then if other then move=true;break end else other=true end end
  if not move then busy=false;return end
  local first,rest={},{}
  for index=0,d-1 do
   local p=queue_base+index*12;local words={};for k=0,10,2 do words[#words+1]=mem:read_u16(p+k) end
   local actor=queue_owners[index];local target=bullets[actor] and first or rest
   target[#target+1]={words=words,actor=actor}
  end
  local index=0
  for _,group in ipairs({first,rest}) do for _,entry in ipairs(group) do
   for k,value in ipairs(entry.words) do mem:write_u16(queue_base+index*12+(k-1)*2,value) end
   queue_owners[index]=entry.actor;index=index+1
  end end
  busy=false
 end
end)
taps[#taps+1]=mem:install_write_tap(queue_base,queue_base+150*12-1,'Metal Black native graphic owners',function(at)
 if not busy and (pc.value==0x25a0 or pc.value==0x25d0) then queue_owners[(at-queue_base)//12]=cpu.state.A4.value end
end)
local root_device=manager.machine.devices[':'];local flip=emu.item(assert(root_device.items['0/m_sprites_flipscreen']))
local scrollx=emu.item(assert(root_device.items['0/m_sprites_master_scrollx']));local scrolly=emu.item(assert(root_device.items['0/m_sprites_master_scrolly']))
local function signed32(value)return value>=0x80000000 and value-0x100000000 or value end
_G.stg_metalb={options=opt,players=players,taps=taps,stats=stats,pending=pending,points=points,queue_owners=queue_owners}
emu.register_frame_done(function()
 frame=frame+1;busy=true
 bullets={}
 local initialized=false
 for _,p in ipairs(players) do local routine=mem:read_u32(p);if routine>=0x35400 and routine<0x35c00 then initialized=true end end
 if initialized then for _,list in ipairs({0x10d040,0x10d04e}) do
  local actor=mem:read_u32(list);local count=mem:read_i16(list+0xa)
  for n=1,count do
   bullets[actor]=mem:read_u32(actor)
   if not priority_taps[actor] then
    local p=actor
    priority_taps[p]=mem:install_read_tap(p+0x34,p+0x35,'Metal Black native projectile display group',function()
     if busy or not bullets[p] then return end
     busy=true;local same=mem:read_u32(p)==bullets[p];busy=false;if same then return 0 end
    end)
    taps[#taps+1]=priority_taps[p]
   end
   actor=mem:read_u32(actor+8)
  end
 end end
 for i,p in ipairs(players) do
  local q=pending[i]
  if q then
   if mem:read_u16(p+0x40)<q.energy and mem:read_i16(p+0x54)<0 then stats.accepted[i]=stats.accepted[i]+1;buttons[i]:clear_value();pending[i]=nil
   elseif frame>=q.deadline then buttons[i]:clear_value();pending[i]=nil;failed_hit[i]=q.hit;stats.failed[i]=stats.failed[i]+1 end
  end
  points[i]=nil
  if mem:read_i16(p+0x20)>0 then
   local flipped=flip:read(0)~=0
   local x=mem:read_i16(p+0x10)+signed32(scrollx:read(0))-(flipped and -3 or 3)-0x60
   local y=mem:read_i16(p+0x14)+signed32(scrolly:read(0))
   if flipped then x=319-x;y=255-y end
   y=y-16
   if x>=0 and y>=0 and x<screen.width and y<screen.height then points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end end
  end
 end
 busy=false
end)

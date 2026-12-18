-- Ryujin: contract only received player shapes; use the native bomb input.
if _G.stg_ryujin then return end
local json=require('json');local f=assert(io.open(os.getenv('STG_OPTIONS'),'rb'));local opt=json.parse(f:read('*a'));f:close()
local cpu=manager.machine.devices[':maincpu'];local m=cpu.spaces.program;local pc=cpu.state.CURPC;local frame=0;local taps={};local pending={};local busy=false;local retry={};local points={};local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]');local draw=dofile(folder..'/hitpoint_style.lua');local screen=manager.machine.screens[':screen']
local players={0x4019c8,0x401a38};local buttons={};local stats={small={0,0},accepted={0,0},requests={0,0},failed={0,0}}
for i,p in ipairs(players) do for _,b in pairs(manager.machine.ioport.ports[':IN0'].fields) do if b.mask==(i==1 and 2 or 16) then buttons[i]=b end end end
for i=1,2 do assert(buttons[i],'Native Ryujin defensive input unavailable') end
local function side(p) for i,v in ipairs(players) do if p==v then return i end end end
local function request(i)
 if pending[i] then return true end
 if not opt.auto or m:read_u8(players[i]+0x67)==0 or frame<(retry[i] or 0) then return false end
 pending[i]={stock=m:read_u8(players[i]+0x67),deadline=frame+4,contact=pc.value};buttons[i]:set_value(1);stats.requests[i]=stats.requests[i]+1;return true
end
local function tap(kind,a,b,name,fn)
 local function cb(at,d) if busy then return end;busy=true;local r=fn(at,d);busy=false;return r end
 taps[#taps+1]=kind=='r' and m:install_read_tap(a,b,name,cb) or m:install_write_tap(a,b,name,cb)
end
local shape_reads={[0xdd5a]=0,[0xdd5c]=2,[0xdd6e]=4,[0xdd80]=6,[0xdde8]=4,[0xddfa]=6}
tap('r',0x30000,0x7ffff,'Ryujin received player shape',function(a,d)
 local at=pc.value;local offset=shape_reads[at];if not opt.small or offset==nil then return end
 local p=cpu.state.A0.value;local i=side(p);if not i then return end
 local ret=m:read_u32(cpu.state.SP.value+44);if ret~=0xd924 and ret~=0xdb2e then return end
 
 local flags=m:read_u8(p+3);local ax=m:read_u16(p+0x12)*8;local ay=m:read_u16(p+0x14)*8
 local width=m:read_u16(p+0x18)*8;local height=m:read_u16(p+0x16)*8
 stats.small[i]=stats.small[i]+1
 if offset==0 then return ((flags&1~=0 and width-ax or ax)-12)&0xffff
 elseif offset==2 then return ((flags&2~=0 and ay or height-ay)-12)&0xffff else return 24 end
end)
for i,p in ipairs(players) do
 tap('r',p+0x34,p+0x35,'Ryujin true received contact',function(a,d)
  if (pc.value==0xd928 or pc.value==0xdb46) and cpu.state.A4.value==p and request(i) then return d|0x100 end
 end)
end
_G.stg_ryujin={players=players,stats=stats,pending=pending,taps=taps,options=opt,points=points}
emu.register_frame_done(function()
 frame=frame+1;busy=true
 for i,q in pairs(pending) do
  if not q.accepted and m:read_u8(players[i]+0x67)<q.stock then q.accepted=true;q.until_frame=frame+30;stats.accepted[i]=stats.accepted[i]+1;buttons[i]:clear_value() end
  if q.accepted and frame>=q.until_frame then pending[i]=nil
  elseif not q.accepted and frame>=q.deadline then buttons[i]:clear_value();pending[i]=nil;retry[i]=frame+30;stats.failed[i]=stats.failed[i]+1;local p=players[i];local hp=m:read_u16(p+0x3a);if hp>0 then m:write_u16(p+0x3a,hp-1);if hp==1 then m:write_u8(p+0x33,m:read_u8(p+0x33)|0x40) end end;m:write_u8(p+0x37,m:read_u8(p+0x37)|(q.contact==0xd928 and 0x10 or 0x40)) end
 end
 for i,p in ipairs(players) do points[i]=nil;if m:read_u16(p+0x3a)>0 and m:read_u8(p+0x36)&0x80~=0 and m:read_u8(p+0x33)&0x40==0 then local x=(m:read_i16(p+0x28)+m:read_i16(p+0x2a))//8-1;local y=m:read_i16(p+0x26)//8;if m:read_u8(0x51800e)&0x10~=0 then x=319-x;y=255-y end;y=y-16;if x>=0 and y>=0 and x<screen.width and y<screen.height then points[i]={x=x,y=y};if opt.dot then draw(screen,x,y,i-1) end end end end
 busy=false
end)

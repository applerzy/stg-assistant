-- Native hit flag -> native defensive button; original hitboxes are unchanged.
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local json=require('json')
local function read(path) local f=assert(io.open(path,'rb'));local s=f:read('*a');f:close();return json.parse(s) end
local cfg=assert(read(folder..'/cave.json')[os.getenv('STG_PROFILE') or emu.romname()])
local opt=read(assert(os.getenv('STG_OPTIONS')))
local mem=manager.machine.devices[':maincpu'].spaces.program
local screen;for _,s in pairs(manager.machine.screens) do screen=s;break end
local draw=dofile(folder..'/hitpoint_style.lua')
if cfg.kind=='beestorm' then dofile(folder..'/beestorm.lua')(cfg,opt,mem,screen,draw);return end
local frame=0;local pending={};local taps={};local buttons={};local restoring=false
local stats={hits={0,0},failed={0,0}}
local function stock(base) return cfg.stock_size==2 and mem:read_u16(base+cfg.stock) or mem:read_u8(base+cfg.stock) end
local function alternate(i) return cfg.alternate and mem:read_u16(cfg.alternate+(i-1)*2) or 0 end
for i=1,2 do
 local port=assert(manager.machine.ioport.ports[cfg.input_port or ':IN'..(i-1)])
 local mask=cfg.button<<((cfg.input_shift or 0)*(i-1))
 for _,field in pairs(port.fields) do if field.mask==mask then buttons[i]=field end end
 assert(buttons[i],'Defensive button not found')
 if opt.auto then
  local base=cfg.base+(i-1)*cfg.stride
  taps[i]=mem:install_write_tap(base,base+1,'STG auto defence',function(a,data,mask)
   if restoring or (data&mask&0x1000)==0 or (data&0x8000)==0 or (mem:read_u16(base)&0x1000)~=0 then return end
   if pending[i] then return data&~0x1000 end
   if stock(base)==0 and alternate(i)==0 or mem:read_u8(base+cfg.inv)~=0 then return end
   pending[i]={deadline=frame+3,stock=stock(base),alternate=alternate(i)}
   stats.hits[i]=stats.hits[i]+1
   buttons[i]:set_value(1)
   -- Only bridge the native button's startup delay, never extend this timer.
   mem:write_u8(base+cfg.inv,3)
   return data&~0x1000
  end)
 end
end
_G.stg_cave={config=cfg,stats=stats,taps=taps,pending=pending}
emu.register_frame_done(function()
 frame=frame+1
 for i=1,2 do
  local base=cfg.base+(i-1)*cfg.stride;local request=pending[i]
  if request then
   if frame>=request.deadline-1 then buttons[i]:set_value(0) end
   if frame>=request.deadline then
    pending[i]=nil
    -- A rejected button must not turn the cancelled hit into free invincibility.
    local special=(emu.romname()=='esprade' or cfg.defence_flag) and (mem:read_u16(base)&(cfg.defence_flag or 0x4000))~=0
    if stock(base)>=request.stock and alternate(i)>=request.alternate and not special and mem:read_u8(base+cfg.inv)<=3 then
     stats.failed[i]=stats.failed[i]+1
     restoring=true;mem:write_u8(base+cfg.inv,0);mem:write_u16(base,mem:read_u16(base)|0x1000);restoring=false
    end
   end
  end
  if opt.dot and (mem:read_u16(base)&0x8000)~=0 then
   local x=(mem:read_i16(base+cfg.x)+(mem:read_i16(base+0x10)-mem:read_i16(base+0x12))/2)/64
   local y=(mem:read_i16(base+cfg.y)+(mem:read_i16(base+0x14)-mem:read_i16(base+0x16))/2)/64
   if cfg.dot_rotation==90 then x,y=y,screen.height-x end
   if x>=0 and y>=0 and x<screen.width and y<screen.height then draw(screen,x,y,i-1) end
  end
 end
end)

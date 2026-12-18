-- Display for the small-hitbox ROM; MAME 0.289. Collision lives in the ROM.
local mem=manager.machine.devices[':maincpu'].spaces.program
local screen=manager.machine.screens[':screen']
local folder=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
local draw=dofile(folder..'/hitpoint_style.lua')
assert(mem:read_u16(0x29fbc)==0x4ef9 and mem:read_u32(0x29fbe)==0x7f200,
    'Requires the Aero Fighters small-hitbox ROM')
emu.register_frame_done(function()
    for i,p in ipairs({0xff06c0,0xff0720}) do
        if (mem:read_u8(p)&0x60)==0x40 then
            local x=((mem:read_u16(p+0x50)~0x8000)+(mem:read_u16(p+0x54)~0x8000))/2
            local y=((mem:read_u16(p+0x52)~0x8000)+(mem:read_u16(p+0x56)~0x8000))/2
            -- Native coordinates are transposed before the driver's rotation.
            draw(screen,y,x,i-1)
        end
    end
end)

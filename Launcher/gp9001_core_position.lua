-- Project a pixel inside the unflipped sprite using the native GP9001 rules.
local function axis(word, scroll, local_flip, layer_flip, size, pixel)
 local start=((word>>7)-scroll)&0x1ff
 if local_flip then
  start=start-7
  if start>=0x1c0 then start=start-0x200 end
 elseif start>=0x180 then
  start=start-0x200
 end
 if layer_flip then start=size-start end
 if local_flip~=layer_flip then return start+7-pixel end
 return start+pixel
end

return function(sprites,slot,scrollx,scrolly,flip,core_x,core_y)
 local attr=sprites:read(slot)
 return axis(sprites:read(slot+2),scrollx,attr&0x1000~=0,flip&0x1000~=0,320,core_x),
        axis(sprites:read(slot+3),scrolly,attr&0x2000~=0,flip&0x2000~=0,240,core_y)
end

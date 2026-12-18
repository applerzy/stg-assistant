-- Keep every non-projectile in its native relative order.
return function(buffer, live, enemy)
 if not next(enemy) then return false end
 local slots,normal,shots={},{},{}
 local disordered=false
 for slot=0,buffer.count-4,4 do
  if live(slot) then
   slots[#slots+1]=slot
   if enemy[slot] then
    shots[#shots+1]=slot
   else
    normal[#normal+1]=slot
    if #shots>0 then disordered=true end
   end
  end
 end
 if not disordered then return false end
 local moved={}
 local i=0
 for _,group in ipairs({normal,shots}) do
  for _,slot in ipairs(group) do
   i=i+1
   local dst=slots[i]
   if dst~=slot then
    for lane=0,3 do moved[dst+lane]=buffer:read(slot+lane) end
   end
  end
 end
 for slot,word in pairs(moved) do buffer:write(slot,word) end
 return true
end

-- A small white core, coloured ring and soft halo. Coordinates are screen pixels.
return function(screen,x,y,player)
 x=math.floor(x)+0.5;y=math.floor(y)+0.5
 local color=player==0 and 0xffff4050 or 0xff40e8ff
 local halo=player==0 and 0x50ff4050 or 0x5040e8ff
 local function disc(radius,fill)
  for row=-math.floor(radius),math.floor(radius) do
   local half=math.sqrt(radius*radius-row*row)
   screen:draw_box(x-half,y+row-0.5,x+half,y+row+0.5,0x00ffffff,fill)
  end
 end
 disc(4.5,halo);disc(3.5,0xb0201020);disc(2.8,color);disc(1.6,0xffffffff)
end

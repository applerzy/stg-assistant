local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
return dofile(dir..'/ssv.lua')

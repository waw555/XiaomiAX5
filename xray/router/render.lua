local m=dofile("/etc/ax5x/policy.lua")
local cfg,node=m.validate(m.read("policy.json"),m.read("nodes.json"))
if cfg.mode=="off" then print("off"); return end
local function write(name,data)
    local f=assert(io.open("/tmp/ax5x/"..name,"w"))
    assert(f:write(data))
    assert(f:close())
end
write("config.json",require("cjson").encode(m.config(cfg,node,arg[1])))
write("macs",table.concat(cfg.macs,"\n").."\n")
print("on")

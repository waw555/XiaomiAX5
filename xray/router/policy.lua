local json = require "cjson"
local M = {}
local dir = "/etc/ax5x/"
function M.read(name)
    local f = io.open(dir .. name)
    if not f then return nil end
    local text = f:read("*a")
    f:close()
    local ok, data = pcall(json.decode, text)
    if ok then return data end
end

function M.validate(input, nodes)
    assert(type(input)=="table")
    if input.mode=="off" then return {mode="off"} end
    assert(input.mode=="domains" or input.mode=="web")
    local node
    for _,n in ipairs(nodes) do if n.key==input.key then node=n end end
    assert(node and #node.key==64)
    local macs, domains = {}, {}
    for _,mac in ipairs(input.macs) do
        local m = mac:upper()
        assert(m:match("^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$") and #macs<64)
        macs[#macs+1]=m
    end
    assert(#macs>0)
    for d in input.domains:lower():gmatch("[^,%s]+") do
        assert(#d<=253 and #domains<128 and d:find("%.") and not d:find("%.%."))
        assert(d:match("^[a-z0-9][a-z0-9.%-]*[a-z0-9]$"))
        for part in d:gmatch("[^.]+") do
            assert(#part<=63 and not part:match("^%-") and not part:match("%-$"))
        end
        domains[#domains+1]=d
    end
    if input.mode=="domains" then assert(#domains>0) end
    return {key=node.key, mode=input.mode, macs=macs, domains=table.concat(domains,"\n")}, node.outbound
end

function M.save(text, nodes)
    assert(type(text)=="string" and #text<=8192)
    local cfg = M.validate(json.decode(text),nodes)
    local file = assert(io.open(dir.."policy.tmp","w"))
    assert(file:write(json.encode(cfg)))
    assert(file:close())
    assert(os.rename(dir.."policy.tmp",dir.."policy.json"))
end

function M.config(cfg, outbound, lan)
    assert(lan and lan:match("^%d+%.%d+%.%d+%.%d+$"))
    local rule = {type="field",outboundTag="vpn"}
    if cfg.mode=="domains" then
        rule.domain={}
        for d in cfg.domains:gmatch("[^%s]+") do table.insert(rule.domain,"domain:"..d) end
    else rule.network="tcp" end
    return {log={loglevel="none"},inbounds={{
        port=12345,listen=lan,protocol="dokodemo-door",
        settings={network="tcp",followRedirect=true},
        sniffing={enabled=true,destOverride={"http","tls"},routeOnly=true}
    }},outbounds={{protocol="freedom",tag="direct"},outbound},routing={rules={rule}}}
end
return M

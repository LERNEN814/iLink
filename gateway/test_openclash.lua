package.path = "gateway/?.lua;" .. package.path
local json = require "luci.jsonc"
local secret = "controller-test-secret"
local requests = {}
local next_raw

local function response(value)
    local body = json.stringify(value)
    local chunked = string.format("%X\r\n%s\r\n0\r\n\r\n", #body, body)
    return "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n" .. chunked
end

local last_port
package.preload["nixio"] = function()
    return { connect = function(_, port)
        last_port = port
        local position = 1
        return {
            setopt = function() end,
            send = function(_, data)
                requests[#requests + 1] = data
                local path = data:match("^%u+%s+([^%s]+)")
                if path == "/version" then
                    next_raw = response({ version = "test-core" })
                elseif path == "/configs" then
                    next_raw = response({ mode = "rule", ["mixed-port"] = 7893 })
                elseif path == "/connections" then
                    next_raw = response({ connections = { { id = "abc-123", upload = 2, download = 3 } } })
                elseif path == "/proxies" then
                    next_raw = response({ proxies = {
                        ["Proxy Select"] = { name = "Proxy Select", type = "Selector", now = "Node 1", all = { "Node 1" } },
                        ["Node 1"] = { name = "Node 1", type = "Shadowsocks", alive = true, history = { { delay = 123 } } }
                    } })
                elseif path:find("/delay", 1, true) then
                    next_raw = response({ delay = 88 })
                else
                    next_raw = "HTTP/1.1 204 No Content\r\nContent-Length: 0\r\n\r\n"
                end
                return #data
            end,
            recv = function()
                if position > #next_raw then return nil end
                local part = next_raw:sub(position, position + 97)
                position = position + #part
                return part
            end,
            close = function() end
        }
    end }
end
package.preload["nixio.fs"] = function()
    return {
        readfile = function() return "/etc/openclash/config/test.yaml\n" end,
        basename = function(p) return tostring(p):match("([^/]+)$") or p end,
    }
end
io.open = function(path)
    assert(path == "/etc/ilink/clash_secret")
    return { read = function() return secret .. "\n" end, close = function() end }
end

package.loaded["ubus"] = nil
package.preload["ubus"] = function() return { connect = function() return nil end } end
local clash = assert(loadfile("gateway/openclash.lua"))()
local status = clash.status()
assert(status.running and status.version == "test-core")
assert(status.backend == "openclash")
assert(last_port == 9090)
assert(status.connections == 1 and status.download == 3)
assert(status.config == "test.yaml")
assert(not json.stringify(status):find(secret, 1, true))
local groups = clash.groups().groups
assert(#groups == 1 and groups[1].nodes[1].delay == 123)
local overview = clash.overview()
assert(overview.running and overview.version == "test-core")
assert(#overview.groups == 1 and overview.groups[1].nodes[1].name == "Node 1")
assert(overview.groups[1].nodes[1].history == nil, "node history must be trimmed")
assert(overview.groups[1].all == nil, "group membership must be trimmed")

assert(clash.select({ group = "Proxy Select", proxy = "Node 1" }).changed)
assert(requests[#requests]:find("PUT /proxies/Proxy%20Select", 1, true))
assert(clash.test_delay({ proxy = "Node 1" }).delay == 88)
assert(clash.close({ id = "abc-123" }).closed)
for _, body in ipairs({
    { group = "../configs", proxy = "Node 1" },
    { group = "Proxy Select", proxy = "Node 1\r\nX-Test: injected" },
    { group = "Proxy/Admin", proxy = "Node 1" }
}) do
    assert(not pcall(clash.select, body), "invalid proxy input must be rejected")
end
assert(not pcall(clash.close, { id = "../configs" }))
assert(clash.mode({ mode = "Global" }).mode == "global")
assert(requests[#requests]:find("PATCH /configs", 1, true))
assert(not pcall(clash.mode, { mode = "invalid" }))

-- Retuor backend via ubus proxy-meta (custom controller port & config name)
package.loaded["openclash"] = nil
package.loaded["ubus"] = nil
package.preload["ubus"] = function()
    return { connect = function()
        return {
            call = function(_, obj, method)
                if obj == "ilink-action" and method == "proxy-meta" then
                    return {
                        backend = "retuor",
                        config = "r3s-openclash.yaml",
                        controllerPort = 19090,
                        configDir = "/etc/retuor/config",
                        coreType = "concord",
                        runningCore = "concord",
                        installedCores = { "mihomo", "concord" },
                    }, 0
                end
                if obj == "ilink-action" and method == "switch-core" then
                    return { ok = true, coreType = "mihomo", backend = "retuor" }, 0
                end
                return {}, 0
            end,
            close = function() end,
        }
    end }
end
local retuor_clash = assert(loadfile("gateway/openclash.lua"))()
local r_status = retuor_clash.status()
assert(r_status.backend == "retuor", "expected retuor backend, got " .. tostring(r_status.backend))
assert(r_status.coreType == "concord" and r_status.runningCore == "concord")
assert(#r_status.installedCores == 2)
assert(retuor_clash.switch_core({ core = "Mihomo" }).coreType == "mihomo")
assert(not pcall(retuor_clash.switch_core, { core = "meow" }))
assert(r_status.config == "r3s-openclash.yaml")
assert(last_port == 19090)
print("OpenClash & Retuor chunked HTTP, filtering and fixed-route tests: OK")

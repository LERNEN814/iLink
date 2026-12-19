-- Service states, WAN throughput, and package updates.
local fs = require "nixio.fs"
local nixio = require "nixio"
local sys = require "luci.sys"
local M = {}

local SERVICES = {
    { id = "openclash", procs = { "mihomo", "concord", "clash" }, label = "OpenClash" },
    { id = "alist", procs = { "alist" }, label = "AList" },
    { id = "aria2", procs = { "aria2c" }, label = "Aria2" },
    { id = "qbittorrent", procs = { "qbittorrent-nox" }, label = "qBittorrent" },
    { id = "fastnet", procs = { "FastNet" }, label = "FastNet" },
    { id = "ddnsto", procs = { "ddnsto", "ddnstod" }, label = "DDNSTO" }
}

local function openclash_uci_enabled()
    local raw = fs.readfile("/etc/config/openclash")
    if not raw then return nil end
    local in_sec = false
    for line in raw:gmatch("[^\r\n]+") do
        local st = line:match("^config%s+([%w_%-]+)")
        if st then
            in_sec = (st == "openclash")
        elseif in_sec then
            local val = line:match("^%s*option%s+enable%s+['\"]?([^'\"%s]+)['\"]?")
            if val then return val == "1" end
        end
    end
    return nil
end

local function proxy_service_state(active)
    local retuor_up = active["mihomo"] == true or active["concord"] == true
    local clash_up = active["clash"] == true
    local retuor_installed = fs.stat and fs.stat("/etc/init.d/retuor") ~= nil
    local oc_installed = fs.stat and fs.stat("/etc/init.d/openclash") ~= nil
    local oc_enabled = openclash_uci_enabled()
    local is_retuor = retuor_up
        or (not clash_up and retuor_installed and (not oc_installed or oc_enabled ~= true))
    if is_retuor then
        return "Retuor", retuor_up
    end
    return "OpenClash", clash_up
end

-- Single-pass /proc scan replaces six sequential `pidof` subshell forks.
local function running_processes()
    local wanted = {}
    for _, s in ipairs(SERVICES) do
        for _, p in ipairs(s.procs) do wanted[p] = false end
    end
    local dir = fs.dir("/proc")
    if not dir then return wanted end
    for name in dir do
        if name:match("^%d+$") then
            local comm = fs.readfile("/proc/" .. name .. "/comm")
            if comm then
                comm = comm:gsub("%s+$", "")
                if wanted[comm] ~= nil then
                    wanted[comm] = true
                else
                    -- /proc/<pid>/comm is capped at 15 bytes (e.g., qbittorrent-nox).
                    local cmd = fs.readfile("/proc/" .. name .. "/cmdline") or ""
                    local exe = cmd:match("^([^%z]+)")
                    if exe then
                        local base = exe:match("([^/]+)$") or exe
                        if wanted[base] ~= nil then wanted[base] = true end
                    end
                end
            end
        end
    end
    return wanted
end

function M.services()
    local active = running_processes()
    local result = {}
    for _, service in ipairs(SERVICES) do
        local label = service.label
        local is_up = false
        if service.id == "openclash" then
            label, is_up = proxy_service_state(active)
        else
            for _, p in ipairs(service.procs) do
                if active[p] == true then is_up = true; break end
            end
        end
        result[#result + 1] = {
            id = service.id,
            label = label,
            running = is_up
        }
    end
    return { services = result }
end

local cached_wan_iface
local cached_wan_at = 0

local function default_wan_device()
    local now = os.time()
    if cached_wan_iface and now - cached_wan_at < 60 then
        return cached_wan_iface
    end
    local route = fs.readfile("/proc/net/route") or ""
    for line in route:gmatch("[^\r\n]+") do
        local iface, dest = line:match("^(%S+)%s+(%S+)")
        if dest == "00000000" and iface then
            cached_wan_iface = iface
            cached_wan_at = now
            return iface
        end
    end
    cached_wan_iface = "eth0"
    cached_wan_at = now
    return "eth0"
end

-- Pure-Lua /proc/net/dev read: avoids spawning ubus + rpcd + sh every second.
function M.traffic()
    local device = default_wan_device()
    local rx, tx = 0, 0
    for line in (fs.readfile("/proc/net/dev") or ""):gmatch("[^\r\n]+") do
        local name, values = line:match("^%s*([%w%.%-]+):%s*(.+)$")
        if name == device then
            local fields = {}
            for value in values:gmatch("%d+") do fields[#fields + 1] = tonumber(value) end
            rx = fields[1] or 0
            tx = fields[9] or 0
            break
        end
    end
    local seconds, micros = nixio.gettimeofday()
    return {
        device = device,
        rx = rx,
        tx = tx,
        ts = seconds + micros / 1000000
    }
end

local function helper(name, arguments)
    local connection = require("ubus").connect()
    if not connection then error("ubus unavailable") end
    local result, code = connection:call("ilink-action", name, arguments or {})
    connection:close()
    if not result or (code and code ~= 0) then error("helper rejected the request") end
    return result
end

function M.exec(body)
    local command = type(body) == "table" and tostring(body.command or "") or ""
    if command == "" then error("empty command") end
    return helper("exec", { command = command })
end

function M.network_snapshot()
    return helper("network-snapshot", { sample = false })
end

function M.network_backups()
    return helper("network-backups", { sample = false })
end

function M.network_restore(body)
    local snapshot = type(body) == "table" and tostring(body.snapshot or "") or ""
    if snapshot == "" then error("missing snapshot") end
    return helper("network-restore", { snapshot = snapshot })
end

function M.network_confirm()
    return helper("network-confirm", { sample = false })
end

function M.service_control(body)
    return helper("service-control", {
        id = type(body) == "table" and body.id or "",
        op = type(body) == "table" and body.op or "",
    })
end

function M.logs(body)
    return helper("logs", {
        filter = type(body) == "table" and body.filter or "all",
        lines = tonumber(type(body) == "table" and body.lines or 80) or 80,
    })
end

function M.wol(body)
    return helper("wol", {
        mac = type(body) == "table" and body.mac or "",
        iface = type(body) == "table" and body.iface or "br-lan",
    })
end

function M.ports()
    return helper("ports", { sample = false })
end

function M.tunnel_cert()
    return helper("tunnel-cert", { sample = false })
end

function M.client_policies()
    return helper("client-policies", { sample = false })
end

function M.client_policy(body)
    return helper("client-policy", {
        ip = type(body) == "table" and body.ip or "",
        mac = type(body) == "table" and body.mac or "",
        policy = type(body) == "table" and body.policy or "default",
        limitMbps = math.floor(tonumber(type(body) == "table" and body.limitMbps or 0) or 0),
    })
end

function M.firmware()
    local releaseText = sys.exec(
        ". /etc/openwrt_release 2>/dev/null; echo \"$DISTRIB_RELEASE\"; echo \"$DISTRIB_TARGET\"; echo \"$DISTRIB_DESCRIPTION\""
    ) or ""
    local release, target, description = releaseText:match("([^%c]*)%c+([^%c]*)%c+([^%c]*)")
    local kernel = (sys.exec("uname -r") or ""):gsub("%s+$", "")
    local available = {}
    for line in (sys.exec("/bin/opkg list-upgradable 2>/dev/null") or ""):gmatch("[^%c]+") do
        local name = line:match("^(%S+)%s+%-")
        if name and name:match("^[%w%.%+_%-]+$") and name ~= "Multiple" then
            available[#available + 1] = name
        end
        if #available > 60 then break end
    end
    table.sort(available)
    return {
        release = release ~= "" and release or "unknown",
        description = description or "",
        target = target or "",
        kernel = kernel,
        available = available,
        count = #available
    }
end

function M.upgrade()
    return helper("upgrade")
end

function M.upgrade_status()
    return helper("upgrade-status")
end

function M.updates()
    local connection = require("ubus").connect()
    if connection then
        local result, code = connection:call("ilink-action", "updates", { refresh = true })
        connection:close()
        if result and (not code or code == 0) and type(result.packages) == "table" then
            return result
        end
    end
    local handle = io.popen("/bin/opkg list-upgradable 2>/dev/null")
    local names = {}
    if handle then
        for line in handle:lines() do
            local name = line:match("^(%S+)%s")
            if name then names[#names + 1] = name end
            if #names > 200 then break end
        end
        handle:close()
    end
    table.sort(names)
    return { count = #names, packages = names }
end

return M

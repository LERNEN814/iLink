-- Fixed Mihomo endpoints. The controller secret never leaves the router.
package.path = "/usr/lib/ilink/?.lua;" .. package.path
local json = require "luci.jsonc"
local nixio = require "nixio"
local fs = require "nixio.fs"
local urlcode = require "urlcode"
local M = {}

local function valid_name(value)
    return type(value) == "string" and #value > 0 and #value <= 512 and
        not value:find("%z") and not value:find("[\r\n]") and
        not value:find("[/\\]") and not value:find("%.%.")
end

local function valid_connection(value)
    return type(value) == "string" and value:match("^[%x%-]+$") and #value <= 64
end

local function read_uci_option(path, section_type, section_name, key)
    local raw = fs.readfile and fs.readfile(path)
    if not raw then return nil end
    local in_sec = false
    for line in raw:gmatch("[^\r\n]+") do
        local st, sn = line:match("^config%s+([%w_%-]+)%s+['\"]?([%w_%-]+)['\"]?")
        if not st then
            st = line:match("^config%s+([%w_%-]+)%s*$")
        end
        if st then
            if section_name then
                in_sec = (st == section_type and sn == section_name)
            else
                in_sec = (st == section_type)
            end
        elseif in_sec then
            local k, v = line:match("^%s*option%s+([%w_%-]+)%s+(.*)$")
            if k == key then
                v = v:gsub("^%s+", ""):gsub("%s+$", "")
                local sq = v:match("^'([^']*)'$")
                if sq then return sq end
                local dq = v:match('^"([^"]*)"$')
                if dq then return dq end
                return v
            end
        end
    end
    return nil
end

local function process_running(names)
    if not fs.dir or not fs.readfile then return false end
    local wanted = {}
    for _, name in ipairs(names) do wanted[name] = true end
    local dir = fs.dir("/proc")
    if not dir then return false end
    for entry in dir do
        if entry:match("^%d+$") then
            local comm = fs.readfile("/proc/" .. entry .. "/comm")
            if comm and wanted[(comm:gsub("%s+$", ""))] then
                return true
            end
        end
    end
    return false
end

local cached_meta
local cached_meta_at = 0

local function invalidate_meta()
    cached_meta = nil
    cached_meta_at = 0
end

local function fallback_meta()
    local backend
    local retuor_enabled = read_uci_option("/etc/config/retuor", "retuor", "main", "enabled")
    local oc_enabled = read_uci_option("/etc/config/openclash", "openclash", "config", "enable")
    local has_retuor = fs.stat and fs.stat("/etc/init.d/retuor") ~= nil
    local has_oc = fs.stat and fs.stat("/etc/init.d/openclash") ~= nil

    if retuor_enabled == "1" then
        backend = "retuor"
    elseif oc_enabled == "1" then
        backend = "openclash"
    elseif process_running({ "mihomo", "concord" }) then
        backend = "retuor"
    elseif process_running({ "clash" }) then
        backend = "openclash"
    elseif has_retuor and (not has_oc or oc_enabled ~= "1") then
        backend = "retuor"
    else
        backend = "openclash"
    end

    local port, config_name, config_dir
    if backend == "retuor" then
        port = tonumber(read_uci_option("/etc/config/retuor", "retuor", "main", "controller_port")) or 9090
        config_name = read_uci_option("/etc/config/retuor", "retuor", "main", "config_file") or ""
        config_dir = "/etc/retuor/config"
    else
        port = tonumber(read_uci_option("/etc/config/openclash", "openclash", "config", "cn_port")) or 9090
        config_name = read_uci_option("/etc/config/openclash", "openclash", "config", "config_path") or ""
        config_dir = "/etc/openclash/config"
    end
    if config_name == "" then
        config_name = (fs.readfile("/etc/ilink/clash_config") or ""):gsub("%s+", "")
    end
    return {
        backend = backend,
        controllerPort = port,
        config = config_name ~= "" and fs.basename(config_name) or "",
        configDir = config_dir,
    }
end

local function proxy_meta()
    local now = os.time()
    if cached_meta and (now - cached_meta_at) < 5 then
        return cached_meta
    end
    local ok_u, ubus = pcall(require, "ubus")
    if ok_u and ubus then
        local conn = ubus.connect()
        if conn then
            local result, code = conn:call("ilink-action", "proxy-meta", { sample = false })
            conn:close()
            if type(result) == "table" and (not code or code == 0) and
                (result.backend == "retuor" or result.backend == "openclash") then
                local port = tonumber(result.controllerPort) or 9090
                if port < 1 or port > 65535 then port = 9090 end
                cached_meta = {
                    backend = result.backend,
                    controllerPort = port,
                    config = fs.basename(tostring(result.config or "")),
                    configDir = tostring(result.configDir or (result.backend == "retuor" and "/etc/retuor/config" or "/etc/openclash/config")),
                    coreType = type(result.coreType) == "string" and result.coreType or nil,
                    runningCore = type(result.runningCore) == "string" and result.runningCore or nil,
                    installedCores = type(result.installedCores) == "table" and result.installedCores or nil,
                }
                cached_meta_at = now
                return cached_meta
            end
        end
    end
    cached_meta = fallback_meta()
    cached_meta_at = now
    return cached_meta
end

local function connection()
    local meta = proxy_meta()
    local socket = nixio.connect("127.0.0.1", meta.controllerPort)
    if not socket then
        local label = meta.backend == "retuor" and "Retuor" or "OpenClash"
        error(label .. " is not reachable")
    end
    socket:setopt("socket", "rcvtimeo", 15)
    socket:setopt("socket", "sndtimeo", 10)
    return socket
end

local function read_clash_secret()
    local handle = io.open("/etc/ilink/clash_secret", "r")
    if not handle then return "" end
    local value = handle:read("*l") or ""
    handle:close()
    return (value:gsub("%s+$", ""))
end

local function request(method, path, body)
    local secret = read_clash_secret()
    local payload = body and json.stringify(body) or ""
    local socket = connection()
    local head = table.concat({
        method .. " " .. path .. " HTTP/1.1\r\n",
        "Host: 127.0.0.1\r\n",
        "Authorization: Bearer " .. secret .. "\r\n",
        "Connection: close\r\n",
        "Content-Type: application/json\r\n",
        "Content-Length: " .. #payload .. "\r\n\r\n",
        payload
    })
    if not socket:send(head) then socket:close(); error("controller write failed") end
    local chunks = {}
    repeat
        local chunk = socket:recv(16384)
        if chunk and #chunk > 0 then chunks[#chunks + 1] = chunk end
    until not chunk or #chunk == 0
    socket:close()
    local raw = table.concat(chunks)
    local header, response_body = raw:match("^(.-)\r\n\r\n(.*)$")
    if not header then error("invalid controller response") end
    local code = tonumber(header:match("^HTTP/%d%.%d%s+(%d+)"))
    if not code or code < 200 or code >= 300 then error("controller request failed") end
    if header:lower():find("transfer%-encoding:%s*chunked") then
        local decoded, position = {}, 1
        while true do
            local line_start, line_end, size_text = response_body:find("^(%x+)[^\r\n]*\r\n", position)
            if not line_start then error("invalid chunked response") end
            local size = tonumber(size_text, 16)
            position = line_end + 1
            if size == 0 then break end
            decoded[#decoded + 1] = response_body:sub(position, position + size - 1)
            position = position + size
            if response_body:sub(position, position + 1) ~= "\r\n" then
                error("invalid chunk terminator")
            end
            position = position + 2
        end
        response_body = table.concat(decoded)
    end
    if #response_body == 0 then return {} end
    return json.parse(response_body) or error("invalid controller JSON")
end

local function clean_node(node, with_now)
    local history = node.history or {}
    local last = history[#history] or {}
    return {
        name = node.name,
        type = node.type,
        alive = node.alive == true,
        delay = tonumber(last.delay) or 0,
        now = with_now and node.now or nil
    }
end

local function current_config()
    local meta = proxy_meta()
    if meta.config and meta.config ~= "" then
        return meta.config
    end
    local value = (fs.readfile("/etc/ilink/clash_config") or ""):gsub("%s+", "")
    return fs.basename(value)
end

function M.status()
    local meta = proxy_meta()
    local version = request("GET", "/version")
    local config = request("GET", "/configs")
    local connections = request("GET", "/connections")
    local upload, download = 0, 0
    for _, item in pairs(connections.connections or {}) do
        upload = upload + (tonumber(item.upload) or 0)
        download = download + (tonumber(item.download) or 0)
    end
    return {
        running = true,
        backend = meta.backend,
        coreType = meta.coreType,
        runningCore = meta.runningCore,
        installedCores = meta.installedCores,
        version = version.version,
        mode = config.mode,
        mixedPort = config["mixed-port"],
        config = meta.config ~= "" and meta.config or current_config(),
        connections = #(connections.connections or {}),
        upload = upload,
        download = download,
        uploadTotal = connections.uploadTotal or 0,
        downloadTotal = connections.downloadTotal or 0
    }
end

function M.connections()
    return { connectionList = request("GET", "/connections").connections or {} }
end

function M.overview()
    local status = M.status()
    status.groups = M.groups().groups
    return status
end

function M.groups()
    local proxies = request("GET", "/proxies").proxies or {}
    local result = {}
    for _, proxy in pairs(proxies) do
        if proxy.type == "Selector" or proxy.type == "URLTest" or proxy.type == "Fallback" then
            local group = clean_node(proxy, true)
            local nodes = {}
            for _, name in ipairs(type(proxy.all) == "table" and proxy.all or {}) do
                if proxies[name] then nodes[#nodes + 1] = clean_node(proxies[name]) end
            end
            group.nodes = nodes
            result[#result + 1] = group
        end
    end
    table.sort(result, function(a, b) return a.name < b.name end)
    return { groups = result }
end

local function quota_of(path)
    local handle = io.open(path, "rb")
    if not handle then return nil, nil end
    local remaining, expire
    local scanned = 0
    for line in handle:lines() do
        scanned = scanned + 1
        if scanned > 4000 then break end
        if not remaining then
            remaining = line:match("剩余流量[^%d]*([%d%.]+%s*[KMGTP]?B)")
        end
        if not expire then
            expire = line:match("套餐到期[:：]%s*[^%d]*([%d]+%-[%d]+%-[%d]+)")
            if not expire and line:find("长期有效", 1, true) then
                expire = "长期有效"
            end
        end
        if remaining and expire then break end
    end
    handle:close()
    return remaining, expire
end

function M.configs()
    local entries = {}
    local meta = proxy_meta()
    local dir_path = meta.configDir
    local current = meta.config ~= "" and meta.config or current_config()
    local iter = fs.dir and fs.dir(dir_path)
    if iter then
        for name in iter do
            if name:match("%.ya?ml$") and #name <= 128 and not name:find("%.%.") then
                local path = dir_path .. "/" .. name
                local stat = fs.stat(path)
                if stat and stat.type == "reg" then
                    local remaining, expire = quota_of(path)
                    entries[#entries + 1] = {
                        name = name,
                        active = name == current,
                        size = stat.size or 0,
                        modified = stat.mtime or 0,
                        remaining = remaining,
                        expire = expire
                    }
                end
            end
        end
    end
    table.sort(entries, function(a, b) return a.name < b.name end)
    local names = {}
    for _, item in ipairs(entries) do names[#names + 1] = item.name end
    return { configs = names, current = current, backend = meta.backend, entries = entries }
end

local function action(name, arguments)
    local connection = require("ubus").connect()
    if not connection then error("ubus unavailable") end
    local result, code = connection:call("ilink-action", name, arguments or {})
    connection:close()
    if not result or (code and code ~= 0) then error("action failed") end
    return result
end

function M.service(body)
    local op = body.op
    if op ~= "start" and op ~= "stop" and op ~= "restart" then
        error("invalid service operation")
    end
    invalidate_meta()
    return action("openclash", { op = op })
end

function M.mode(body)
    local mode = type(body) == "table" and tostring(body.mode or ""):lower() or ""
    if mode ~= "rule" and mode ~= "global" and mode ~= "direct" then
        error("invalid mode")
    end
    request("PATCH", "/configs", { mode = mode })
    return { mode = mode }
end

function M.group_delay(body)
    if not valid_name(body.group) then
        error("invalid group")
    end
    local result = request(
        "GET",
        "/group/" .. urlcode.escape(body.group) ..
            "/delay?timeout=8000&url=" ..
            urlcode.escape("http://www.gstatic.com/generate_204")
    )
    local delays = {}
    for name, delay in pairs(result or {}) do
        delays[name] = tonumber(delay) or 0
    end
    return { group = body.group, delays = delays }
end

function M.switch_config(body)
    local name = body.name
    if type(name) ~= "string" or not name:match("^[%w_%-%.]+%.ya?ml$") or name:find("%.%.") then
        error("invalid config name")
    end
    invalidate_meta()
    return action("switch-config", { name = name })
end

function M.switch_core(body)
    local core = type(body) == "table" and tostring(body.core or ""):lower() or ""
    if core ~= "mihomo" and core ~= "concord" then
        error("invalid core type")
    end
    invalidate_meta()
    local res = action("switch-core", { core = core })
    if type(res) == "table" and res.error then error(res.error) end
    return res
end

function M.ipcheck()
    local connection = require("ubus").connect()
    if not connection then error("ubus unavailable") end
    local result, code = connection:call("ilink-action", "ipcheck", { sample = false })
    connection:close()
    if not result or (code and code ~= 0) then error("helper rejected the request") end
    return result
end

function M.subscription(body)
    local name = body.name
    if type(name) ~= "string" or not name:match("^[%w_%-]+") then
        error("invalid subscription name")
    end
    local result = action("subscription-info", { name = (name:gsub("%.ya?ml$", "")) })
    local upload = tonumber(result.upload) or 0
    local download = tonumber(result.download) or 0
    local total = tonumber(result.total) or 0
    return {
        upload = upload,
        download = download,
        used = upload + download,
        total = total,
        expire = tonumber(result.expire) or 0,
        percent = total > 0 and math.min(1, (upload + download) / total) or nil
    }
end

function M.select(body)
    if not valid_name(body.group) or not valid_name(body.proxy) then
        error("invalid group or proxy")
    end
    request("PUT", "/proxies/" .. urlcode.escape(body.group), { name = body.proxy })
    return { changed = true }
end

function M.test_delay(body)
    if not valid_name(body.proxy) then error("invalid proxy") end
    local result = request("GET", "/proxies/" .. urlcode.escape(body.proxy) ..
        "/delay?timeout=8000&url=" .. urlcode.escape("http://www.gstatic.com/generate_204"))
    return { proxy = body.proxy, delay = tonumber(result.delay) or 0 }
end

function M.close(body)
    if not valid_connection(body.id) then error("invalid connection id") end
    request("DELETE", "/connections/" .. body.id)
    return { closed = true }
end

function M.rules()
    return action("openclash-rules", { sample = false })
end

function M.rule_action(body)
    if type(body) ~= "table" then error("invalid body") end
    local target = tostring(body.target or "")
    local res = action("openclash-rule", {
        target = target,
        action = tostring(body.action or ""),
        group = tostring(body.group or "🎯 最终出口"),
    })
    if res.error then error(res.error) end

    -- Evict matching active connections so new rules take effect cleanly.
    local clean_target = target:gsub("^%s+", ""):gsub("%s+$", ""):gsub(":%d+$", ""):lower()
    if clean_target ~= "" then
        local ok_c, conns = pcall(request, "GET", "/connections")
        if ok_c and type(conns) == "table" then
            for _, item in ipairs(conns.connections or {}) do
                local meta = type(item.metadata) == "table" and item.metadata or {}
                local h = tostring(meta.host or ""):lower()
                local dip = tostring(meta.destinationIP or "")
                if (h == clean_target or dip == clean_target) and valid_connection(item.id) then
                    pcall(request, "DELETE", "/connections/" .. item.id)
                end
            end
        end
    end

    if body.reload == true then
        action("openclash", { op = "restart" })
        res.reloaded = true
    end
    return res
end

function M.import_config(body)
    if type(body) ~= "table" then error("invalid body") end
    local res = action("openclash-import", {
        name = tostring(body.name or ""),
        url = tostring(body.url or ""),
        autoUpdate = body.autoUpdate == true,
    })
    if res.error then error(res.error) end
    return res
end

function M.delete_config(body)
    if type(body) ~= "table" then error("invalid body") end
    local res = action("openclash-delete", { name = tostring(body.name or "") })
    if res.error then error(res.error) end
    return res
end

function M.logs(body)
    return action("openclash-logs", {
        lines = tonumber(type(body) == "table" and body.lines or 60) or 60,
    })
end

function M.watchdog_status()
    return action("openclash-watchdog", { action = "status", enabled = false, group = "" })
end

function M.set_watchdog(body)
    if type(body) ~= "table" then error("invalid body") end
    return action("openclash-watchdog", {
        action = "set",
        enabled = body.enabled == true,
        group = tostring(body.group or "🎯 最终出口"),
    })
end

local function append_failover_log(line)
    local raw = fs.readfile("/tmp/ilink-failover.log") or ""
    local lines = {}
    for item in raw:gmatch("[^\r\n]+") do
        lines[#lines + 1] = item
        if #lines >= 39 then table.remove(lines, 1) end
    end
    lines[#lines + 1] = line
    fs.writefile("/tmp/ilink-failover.log", table.concat(lines, "\n") .. "\n")
end

function M.failover(body)
    local requested = type(body) == "table" and body.group or nil
    local groups = M.groups().groups or {}
    local target_group
    for _, g in ipairs(groups) do
        if requested and g.name == requested then
            target_group = g
            break
        end
    end
    if not target_group then
        for _, g in ipairs(groups) do
            if g.name:find("最终出口", 1, true) then
                target_group = g
                break
            end
        end
    end
    if not target_group then
        for _, g in ipairs(groups) do
            if g.type == "Selector" and g.name ~= "GLOBAL" then
                target_group = g
                break
            end
        end
    end
    if not target_group then error("no proxy group found") end

    local gname = target_group.name
    local current = target_group.now or ""
    if current ~= "" and current ~= "DIRECT" and current ~= "REJECT" then
        local ok_d, d = pcall(request, "GET",
            "/proxies/" .. urlcode.escape(current) ..
            "/delay?timeout=5000&url=" .. urlcode.escape("http://www.gstatic.com/generate_204"))
        local delay = ok_d and type(d) == "table" and tonumber(d.delay) or 0
        if delay and delay > 0 and delay <= 2500 then
            return {
                checked = true,
                switched = false,
                group = gname,
                current = current,
                delay = delay,
            }
        end
    end

    local ok_gd, gd = pcall(M.group_delay, { group = gname })
    local delays = ok_gd and type(gd) == "table" and gd.delays or {}
    local best_name, best_delay
    for _, node in ipairs(target_group.nodes or {}) do
        local n = node.name
        if n ~= current and n ~= "DIRECT" and n ~= "REJECT" and n ~= "PASS" then
            local d = tonumber(delays[n]) or 0
            if d > 0 and (not best_delay or d < best_delay) then
                best_name, best_delay = n, d
            end
        end
    end
    if not best_name then
        return {
            checked = true,
            switched = false,
            group = gname,
            current = current,
            delay = 0,
            message = "未找到可用的更优备选节点",
        }
    end

    M.select({ group = gname, proxy = best_name })
    append_failover_log(os.date("%Y-%m-%d %H:%M:%S") .. " " .. gname .. ": " .. current .. " -> " .. best_name .. " (" .. tostring(best_delay) .. "ms)")
    return {
        checked = true,
        switched = true,
        group = gname,
        from = current,
        to = best_name,
        delay = best_delay,
    }
end

if type(arg) == "table" and arg[1] == "--watchdog" then
    local raw = fs.readfile("/etc/ilink/watchdog.json")
    if raw then
        local ok, cfg = pcall(json.parse, raw)
        if ok and type(cfg) == "table" and cfg.enabled == true then
            pcall(M.failover, { group = cfg.group })
        end
    end
end

return M

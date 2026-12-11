-- FastNet proxy: fixed endpoints, buffered result.
-- The router runs FastNet's web service on 127.0.0.1:3200; the phone never
-- talks to it directly and no caller-supplied path or query reaches it.
local json = require "luci.jsonc"
local nixio = require "nixio"
local M = {}

local HOST, PORT = "127.0.0.1", 3200
local MAX_BODY = 512 * 1024
local KEEP_LOGS = 40

local routes = {
    quick = "/api/quick/stream",
    nat = "/api/nat",
    ipv6 = "/api/ipv6/stream"
}

local function read_stream(path, timeout)
    local socket = nixio.connect(HOST, PORT)
    if not socket then error("FastNet is not reachable") end
    socket:setopt("socket", "rcvtimeo", timeout)
    socket:setopt("socket", "sndtimeo", 5)
    local request = table.concat({
        "GET " .. path .. " HTTP/1.1\r\n",
        "Host: 127.0.0.1\r\n",
        "Accept: text/event-stream, application/json\r\n",
        "Connection: close\r\n\r\n"
    })
    if not socket:send(request) then socket:close(); error("FastNet write failed") end
    local chunks, total = {}, 0
    while true do
        local chunk = socket:recv(16384)
        if not chunk or #chunk == 0 then break end
        total = total + #chunk
        if total > MAX_BODY then socket:close(); error("FastNet response too large") end
        chunks[#chunks + 1] = chunk
    end
    socket:close()
    local raw = table.concat(chunks)
    local header, body = raw:match("^(.-)\r\n\r\n(.*)$")
    if not header then error("invalid FastNet response") end
    local code = tonumber(header:match("^HTTP/%d%.%d%s+(%d+)"))
    if not code or code < 200 or code >= 300 then error("FastNet request failed") end
    if header:lower():find("transfer%-encoding:%s*chunked") then
        local decoded, position = {}, 1
        while true do
            local _, stop, size_text = body:find("^(%x+)[^\r\n]*\r\n", position)
            if not stop then break end
            local size = tonumber(size_text, 16)
            position = stop + 1
            if size == 0 then break end
            decoded[#decoded + 1] = body:sub(position, position + size - 1)
            position = position + size + 2
        end
        body = table.concat(decoded)
    end
    return body
end

local function parse_sse(raw)
    local summary, stages, logs = {}, {}, {}
    -- /api/nat answers with plain JSON; the others stream SSE.
    if raw:match("^%s*{") then
        local ok, value = pcall(json.parse, raw)
        if ok and type(value) == "table" then
            local output = value.output
            value.output = nil
            if type(output) == "string" and output ~= "" then
                for line in output:gmatch("[^%c]+") do logs[#logs + 1] = line end
            end
            return { summary = value, stages = stages, logs = logs }
        end
    end
    local event
    for line in raw:gmatch("[^\r\n]+") do
        local name = line:match("^event:%s*(.*)$")
        if name then
            event = name
        else
            local data = line:match("^data:%s?(.*)$")
            if data then
                if event == "log" then
                    logs[#logs + 1] = data
                elseif event == "progress" or event == "summary" or event == "stage" then
                    local ok, value = pcall(json.parse, data)
                    if ok and type(value) == "table" then
                        if event == "stage" then
                            stages[#stages + 1] = value
                        else
                            for key, item in pairs(value) do summary[key] = item end
                        end
                    end
                elseif event == "error" then
                    summary.error = data
                end
            end
        end
    end
    if #logs > KEEP_LOGS then
        local tail = {}
        for index = #logs - KEEP_LOGS + 1, #logs do tail[#tail + 1] = logs[index] end
        logs = tail
    end
    return { summary = summary, stages = stages, logs = logs }
end

local function bxor(a, b)
    local res, bit = 0, 1
    while a > 0 or b > 0 do
        local ra, rb = a % 2, b % 2
        if ra ~= rb then res = res + bit end
        a = math.floor(a / 2)
        b = math.floor(b / 2)
        bit = bit * 2
    end
    return res
end

local function u16(s, i)
    local b1, b2 = s:byte(i, i + 1)
    return b1 * 256 + b2
end

local function parse_stun_response(data, txid)
    if type(data) ~= "string" or #data < 20 then return nil end
    local mtype = u16(data, 1)
    local mlen = u16(data, 3)
    local b5, b6, b7, b8 = data:byte(5, 8)
    if mtype ~= 0x0101 or b5 ~= 0x21 or b6 ~= 0x12 or b7 ~= 0xa4 or b8 ~= 0x42 then
        return nil
    end
    if txid and data:sub(9, 20) ~= txid then return nil end

    local limit = math.min(#data, 20 + mlen)
    local pos = 21
    local mapped_ip, mapped_port, xor_ip, xor_port, other_ip, other_port
    while pos + 3 <= limit do
        local atype = u16(data, pos)
        local alen = u16(data, pos + 2)
        local v = pos + 4
        if v + alen - 1 > limit then break end
        if (atype == 0x0020 or atype == 0x8020) and alen >= 8 and data:byte(v + 1) == 0x01 then
            xor_port = bxor(u16(data, v + 2), 0x2112)
            xor_ip = string.format("%d.%d.%d.%d",
                bxor(data:byte(v + 4), 0x21),
                bxor(data:byte(v + 5), 0x12),
                bxor(data:byte(v + 6), 0xa4),
                bxor(data:byte(v + 7), 0x42))
        elseif atype == 0x0001 and alen >= 8 and data:byte(v + 1) == 0x01 then
            mapped_port = u16(data, v + 2)
            mapped_ip = string.format("%d.%d.%d.%d", data:byte(v + 4, v + 7))
        elseif (atype == 0x802c or atype == 0x0005) and alen >= 8 and data:byte(v + 1) == 0x01 then
            other_port = u16(data, v + 2)
            other_ip = string.format("%d.%d.%d.%d", data:byte(v + 4, v + 7))
        end
        local padded = alen + ((4 - (alen % 4)) % 4)
        pos = v + padded
    end
    local ip = xor_ip or mapped_ip
    local port = xor_port or mapped_port
    if not ip or not port then return nil end
    return { ip = ip, port = port, otherIp = other_ip, otherPort = other_port }
end

local function make_txid()
    local sec, usec = 0, 0
    if nixio.gettimeofday then sec, usec = nixio.gettimeofday() end
    math.randomseed((sec + usec) % 2147483647)
    local t = {}
    for i = 1, 12 do t[i] = string.char(math.random(0, 255)) end
    return table.concat(t)
end

local function stun_probe(sock, ip, port, change_flags)
    local txid = make_txid()
    local attr = ""
    if change_flags and change_flags > 0 then
        attr = string.char(0x00, 0x03, 0x00, 0x04, 0x00, 0x00, 0x00, change_flags)
    end
    local pkt = string.char(0x00, 0x01, 0x00, #attr, 0x21, 0x12, 0xa4, 0x42) .. txid .. attr
    for _ = 1, 2 do
        sock:sendto(pkt, ip, port)
        local data = sock:recv(1024)
        local parsed = parse_stun_response(data, txid)
        if parsed then return parsed end
    end
    return nil
end

local function resolve_ipv4(host)
    if not nixio.getaddrinfo then return nil end
    local ok, infos = pcall(nixio.getaddrinfo, host, "inet")
    if ok and type(infos) == "table" and infos[1] then
        return infos[1].address
    end
    return nil
end

local function probe_nat_stun()
    local logs = { "FastNet 内置 STUN 超时，启用 RFC 5780 多源探测..." }
    local servers = {
        { host = "stun.miwifi.com", port = 3478 },
        { host = "stun.cloudflare.com", port = 3478 },
    }
    local primary, primary_name
    local sock = nixio.socket and nixio.socket("inet", "dgram")
    if not sock then return nil end
    local ok_run, result = pcall(function()
        sock:setopt("socket", "rcvtimeo", 2)
        pcall(function() sock:bind("0.0.0.0", 0) end)

        for _, srv in ipairs(servers) do
            local ip = resolve_ipv4(srv.host)
            if ip then
                local res = stun_probe(sock, ip, srv.port, 0)
                if res then
                    primary = res
                    primary_name = srv.host .. ":" .. srv.port .. " (" .. ip .. ")"
                    srv.resolved = ip
                    break
                end
            end
        end
        if not primary then return nil end

        local mapped = primary.ip .. ":" .. tostring(primary.port)
        logs[#logs + 1] = "STUN 1 (" .. primary_name .. ") -> 映射 " .. mapped

        local second_host, second_ip, second_port
        if primary.otherIp and primary.otherPort then
            second_ip, second_port = primary.otherIp, primary.otherPort
            second_host = second_ip .. ":" .. tostring(second_port)
        else
            local alt = servers[2].resolved or resolve_ipv4(servers[2].host)
            if alt then
                second_ip, second_port = alt, servers[2].port
                second_host = servers[2].host .. ":" .. tostring(second_port)
            end
        end

        local nat_type = "Cone NAT (NAT1-3)"
        local mapping = "待定 (无第二 STUN 服务器)"
        local filtering = "待定"

        if second_ip then
            local secondary = stun_probe(sock, second_ip, second_port, 0)
            if secondary then
                local m2 = secondary.ip .. ":" .. tostring(secondary.port)
                logs[#logs + 1] = "STUN 2 (" .. second_host .. ") -> 映射 " .. m2
                if m2 ~= mapped then
                    return {
                        natType = "Symmetric NAT (NAT4)",
                        mappedAddress = mapped,
                        stunServer = primary_name,
                        mapping = "依赖目标 (Endpoint-Dependent)",
                        filtering = "未测 (对称型 NAT)",
                        logs = logs,
                    }
                end
                mapping = "独立映射 (Endpoint-Independent)"
            end
        end

        if primary.otherIp and primary.otherPort then
            local p_ip = servers[1].resolved
            if p_ip then
                if stun_probe(sock, p_ip, servers[1].port, 0x06) then
                    nat_type = "Full Cone NAT (NAT1)"
                    filtering = "全开放 (Endpoint-Independent)"
                elseif stun_probe(sock, p_ip, servers[1].port, 0x02) then
                    nat_type = "Restricted Cone NAT (NAT2)"
                    filtering = "IP 限制 (Address-Dependent)"
                else
                    nat_type = "Port Restricted Cone NAT (NAT3)"
                    filtering = "IP+端口限制 (Address & Port-Dependent)"
                end
                logs[#logs + 1] = "过滤行为探测完成: " .. nat_type
            end
        else
            filtering = "服务器未提供备用 IP，仅验证独立映射"
        end

        return {
            natType = nat_type,
            mappedAddress = mapped,
            stunServer = primary_name,
            mapping = mapping,
            filtering = filtering,
            logs = logs,
        }
    end)
    pcall(function() sock:close() end)
    if ok_run then return result end
    return nil
end

function M.quick()
    local res = parse_sse(read_stream(routes.quick, 120))
    if res.summary and res.summary.natError then
        local stun = probe_nat_stun()
        if stun then
            res.summary.natError = nil
            res.summary.natType = stun.natType
            res.summary.mappedAddress = stun.mappedAddress
            for _, line in ipairs(stun.logs or {}) do
                res.logs[#res.logs + 1] = line
            end
        end
    end
    return res
end

function M.nat()
    local res = parse_sse(read_stream(routes.nat, 45))
    if res.summary and res.summary.error then
        local stun = probe_nat_stun()
        if stun then
            res.summary.error = nil
            res.summary.natType = stun.natType
            res.summary.mappedAddress = stun.mappedAddress
            res.summary.stunServer = stun.stunServer
            res.summary.mapping = stun.mapping
            res.summary.filtering = stun.filtering
            for _, line in ipairs(stun.logs or {}) do
                res.logs[#res.logs + 1] = line
            end
        end
    end
    return res
end

function M.ipv6() return parse_sse(read_stream(routes.ipv6, 45)) end

M._bxor = bxor
M._parse_stun_response = parse_stun_response
M.routes = routes
return M

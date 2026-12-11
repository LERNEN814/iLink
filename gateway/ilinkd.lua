#!/usr/bin/lua
-- Persistent HTTP/1.1 daemon for the iLink gateway.
-- Runs as unprivileged user `ilink` behind `uhttpd -F`, eliminating per-request
-- Lua CGI process spawns, keeping ubus/AList sessions warm in RAM, enforcing
-- a real global rate limit, and passing HTTP Range headers intact.
package.path = "/usr/lib/ilink/?.lua;" .. package.path

local nixio = require "nixio"
local gateway_loader = loadfile("/usr/lib/ilink/gateway.lua") or assert(loadfile("gateway/gateway.lua"))
gateway_loader()

local PORT = tonumber(arg[1]) or 8090
local BIND_ADDR = arg[2] or "127.0.0.1"
local MAX_CHILDREN = 16
local MAX_KEEPALIVE_REQS = 16
local HEADER_LIMIT = 16384
local JSON_BODY_LIMIT = 65536
local UPLOAD_B64_LIMIT = 48 * 1024 * 1024
local RAW_UPLOAD_LIMIT = 512 * 1024 * 1024
local RATE_LIMIT_PER_SEC = 120

local FAST_ROUTES = {
    ["/status"] = true,
    ["/v1/status"] = true,
    ["/clients"] = true,
    ["/v1/clients"] = true,
    ["/network"] = true,
    ["/v1/network"] = true,
    ["/v1/dashboard"] = true,
    ["/v1/system/traffic"] = true,
    ["/v1/system/services"] = true,
    ["/v1/files/storage"] = true,
    ["/v1/files/list"] = true,
    ["/v1/files/mkdir"] = true,
    ["/v1/files/rename"] = true,
    ["/v1/files/remove"] = true,
    ["/v1/files/stream-ticket"] = true,
    ["/v1/openclash/status"] = true,
    ["/v1/openclash/select"] = true,
    ["/v1/openclash/mode"] = true,
    ["/v1/openclash/rules"] = true,
    ["/v1/openclash/logs"] = true,
    ["/v1/openclash/watchdog"] = true,
    ["/v1/system/ports"] = true,
    ["/v1/system/tunnel-cert"] = true,
    ["/v1/system/client-policies"] = true,
}

local LARGE_JSON_ROUTES = {
    ["/v1/alist/upload"] = true,
    ["/v1/files/upload"] = true,
}

local active_children = {}
local rate_sec = 0
local rate_count = 0

local function send_all(client, data)
    if not data or #data == 0 then return true end
    local total = #data
    local offset = 1
    while offset <= total do
        local chunk = offset == 1 and data or data:sub(offset)
        local sent, code = client:send(chunk)
        if not sent then
            -- Retry only on EINTR; EAGAIN means sndtimeo expired on a stalled client.
            if code ~= 4 then
                return false
            end
        elseif sent <= 0 then
            return false
        else
            offset = offset + sent
        end
    end
    return true
end

local function reap_children()
    while true do
        local pid = nixio.waitpid(-1, "nohang")
        if not pid or pid <= 0 then break end
        active_children[pid] = nil
    end
end

local function active_child_count()
    local count = 0
    for _ in pairs(active_children) do count = count + 1 end
    return count
end

local function check_rate_limit()
    local now = os.time()
    if now ~= rate_sec then
        rate_sec = now
        rate_count = 0
    end
    rate_count = rate_count + 1
    return rate_count <= RATE_LIMIT_PER_SEC
end

local function send_simple_http(client, status_line, body_json, keep_alive)
    local conn = keep_alive and "keep-alive" or "close"
    local payload = body_json or ""
    local head = table.concat({
        "HTTP/1.1 " .. status_line .. "\r\n",
        "Content-Type: application/json; charset=utf-8\r\n",
        "Cache-Control: no-store\r\n",
        "X-Content-Type-Options: nosniff\r\n",
        "Connection: " .. conn .. "\r\n",
        "Content-Length: " .. #payload .. "\r\n\r\n",
        payload
    })
    return send_all(client, head)
end

local function parse_target(target)
    local path, query = target:match("^([^?]*)%?(.*)$")
    if not path then
        path, query = target, ""
    end
    -- Backward compatibility for legacy `/s?ticket=...` video stream links.
    if path == "/s" then
        path = "/v1/files/stream"
    end
    return path, query
end

local function read_request(client, leftover)
    local buffer = leftover or ""
    local header_end, sep_len
    while true do
        local crlf = buffer:find("\r\n\r\n", 1, true)
        if crlf then
            header_end, sep_len = crlf, 4
            break
        end
        local lf = buffer:find("\n\n", 1, true)
        if lf then
            header_end, sep_len = lf, 2
            break
        end
        if #buffer >= HEADER_LIMIT then
            return nil, "header_too_large"
        end
        local chunk = client:recv(4096)
        if not chunk or #chunk == 0 then
            if #buffer == 0 then return nil, "eof" end
            return nil, "incomplete"
        end
        buffer = buffer .. chunk
    end

    local head_text = buffer:sub(1, header_end - 1)
    local rest = buffer:sub(header_end + sep_len)
    local request_line = head_text:match("^([^\r\n]*)") or ""
    local method, target, proto = request_line:match("^(%u+)%s+(%S+)%s+(HTTP/%d%.%d)$")
    if not method then
        return nil, "bad_request"
    end

    local headers = {}
    for name, value in head_text:gmatch("\n([%w%-]+):%s*([^\r\n]*)") do
        headers[name:lower()] = value:gsub("%s+$", "")
    end

    local te = (headers["transfer-encoding"] or ""):lower()
    if te ~= "" then
        return nil, "unsupported_te"
    end

    local content_length = tonumber(headers["content-length"] or "0")
    if not content_length or content_length < 0 then
        return nil, "bad_length"
    end

    local path, query = parse_target(target)
    local conn_hdr = (headers["connection"] or ""):lower()
    local keep_alive = (proto == "HTTP/1.1" and conn_hdr ~= "close")
        or (proto == "HTTP/1.0" and conn_hdr == "keep-alive")

    return {
        method = method,
        path = path,
        query = query,
        headers = headers,
        content_length = content_length,
        keep_alive = keep_alive,
        rest = rest,
    }, nil
end

local function read_exact_body(client, rest, length, max_limit)
    if length > max_limit then
        return nil, nil, "too_large"
    end
    if length == 0 then
        return "{}", rest, nil
    end
    local chunks = {}
    local have = #rest
    if have >= length then
        local body = rest:sub(1, length)
        return body, rest:sub(length + 1), nil
    end
    if have > 0 then
        chunks[#chunks + 1] = rest
    end
    local remaining = length - have
    while remaining > 0 do
        local chunk = client:recv(math.min(16384, remaining))
        if not chunk or #chunk == 0 then
            return nil, "", "eof"
        end
        chunks[#chunks + 1] = chunk
        remaining = remaining - #chunk
    end
    return table.concat(chunks), "", nil
end

local function cgi_to_http_writer(client, keep_alive)
    local head_buf = {}
    local headers_sent = false
    local conn = keep_alive and "keep-alive" or "close"
    return function(chunk)
        if headers_sent then
            return send_all(client, chunk)
        end
        head_buf[#head_buf + 1] = chunk
        local joined = table.concat(head_buf)
        local sep = joined:find("\r\n\r\n", 1, true)
        if not sep then
            return true
        end
        headers_sent = true
        local cgi_head = joined:sub(1, sep - 1)
        local body_start = joined:sub(sep + 4)
        local status_line = "200 OK"
        local out_headers = {}
        for line in cgi_head:gmatch("[^\r\n]+") do
            local st = line:match("^[Ss]tatus:%s*(.+)$")
            if st then
                status_line = st
            else
                local k, v = line:match("^([^:]+):%s*(.*)$")
                if k and k:lower() ~= "connection" then
                    out_headers[#out_headers + 1] = k .. ": " .. v .. "\r\n"
                end
            end
        end
        local http_head = "HTTP/1.1 " .. status_line .. "\r\n"
            .. "Connection: " .. conn .. "\r\n"
            .. table.concat(out_headers) .. "\r\n"
        if not send_all(client, http_head) then return false end
        if #body_start > 0 then
            return send_all(client, body_start)
        end
        return true
    end
end

local function dispatch_request(client, req, body_text, keep_alive)
    local writer = cgi_to_http_writer(client, keep_alive)
    local env = {
        PATH_INFO = req.path,
        REQUEST_METHOD = req.method,
        HTTP_AUTHORIZATION = req.headers["authorization"],
        QUERY_STRING = req.query,
        HTTP_RANGE = req.headers["range"] or "",
        REQUEST_BODY = body_text or "{}",
        SKIP_RATE_LIMIT = true,
        SEND = writer,
    }
    if req.path == "/v1/files/upload-raw" then
        if req.content_length > RAW_UPLOAD_LIMIT then
            send_simple_http(client, "413 Payload Too Large", '{"error":"upload_too_large"}', false)
            return false
        end
        local remaining = req.content_length
        local rest = req.rest
        env.READ_CHUNK = function(size)
            if remaining <= 0 then return nil end
            local want = math.min(size or 65536, remaining)
            if #rest > 0 then
                local take = rest:sub(1, want)
                rest = rest:sub(#take + 1)
                remaining = remaining - #take
                return take
            end
            local chunk = client:recv(want)
            if not chunk or #chunk == 0 then
                remaining = 0
                return nil
            end
            remaining = remaining - #chunk
            return chunk
        end
    end
    handle_request(env, writer)
    return keep_alive
end

local function handle_client_inline(client, initial_req)
    local req = initial_req
    local leftover = ""
    local count = 0
    while req do
        count = count + 1
        local keep = req.keep_alive and count < MAX_KEEPALIVE_REQS and FAST_ROUTES[req.path] == true
        local max_len = LARGE_JSON_ROUTES[req.path] and UPLOAD_B64_LIMIT or JSON_BODY_LIMIT
        local body, next_rest, err = read_exact_body(client, req.rest, req.content_length, max_len)
        if err then
            local status = err == "too_large" and "413 Payload Too Large" or "400 Bad Request"
            send_simple_http(client, status, '{"error":"' .. err .. '"}', false)
            return
        end
        leftover = next_rest
        if not dispatch_request(client, req, body, keep) then
            return
        end
        if not keep then return end
        client:setopt("socket", "rcvtimeo", 10)
        local next_req, rerr = read_request(client, leftover)
        if not next_req then
            if rerr ~= "eof" then
                send_simple_http(client, "400 Bad Request", '{"error":"' .. rerr .. '"}', false)
            end
            return
        end
        if not FAST_ROUTES[next_req.path] then
            -- Slow/streaming route arrived on a keep-alive socket: handle and close.
            if not check_rate_limit() then
                send_simple_http(client, "429 Too Many Requests", '{"error":"rate_limited"}', false)
                return
            end
            local slow_max = LARGE_JSON_ROUTES[next_req.path] and UPLOAD_B64_LIMIT or JSON_BODY_LIMIT
            if next_req.path == "/v1/files/upload-raw" then
                dispatch_request(client, next_req, "{}", false)
            else
                local sbody, _, serr = read_exact_body(client, next_req.rest, next_req.content_length, slow_max)
                if serr then
                    send_simple_http(client, "400 Bad Request", '{"error":"' .. serr .. '"}', false)
                    return
                end
                dispatch_request(client, next_req, sbody, false)
            end
            return
        end
        if not check_rate_limit() then
            send_simple_http(client, "429 Too Many Requests", '{"error":"rate_limited"}', false)
            return
        end
        req = next_req
    end
end

-- Expose helpers for unit testing without binding sockets when required as a module.
if arg[0] and not arg[0]:find("ilinkd%.lua$") then
    return {
        parse_target = parse_target,
        send_all = send_all,
        FAST_ROUTES = FAST_ROUTES,
    }
end

local server = nixio.socket("inet", "stream")
server:setsockopt("socket", "reuseaddr", 1)
if not server:bind(BIND_ADDR, PORT) then
    io.stderr:write("ilinkd: cannot bind " .. BIND_ADDR .. ":" .. PORT .. "\n")
    os.exit(1)
end
if not server:listen(64) then
    io.stderr:write("ilinkd: cannot listen\n")
    os.exit(1)
end

while true do
    reap_children()
    local client = server:accept()
    if client then
        client:setopt("socket", "rcvtimeo", 15)
        client:setopt("socket", "sndtimeo", 60)
        local req, err = read_request(client, "")
        if not req then
            if err ~= "eof" then
                send_simple_http(client, "400 Bad Request", '{"error":"' .. err .. '"}', false)
            end
            pcall(function() client:close() end)
        elseif not check_rate_limit() then
            send_simple_http(client, "429 Too Many Requests", '{"error":"rate_limited"}', false)
            pcall(function() client:close() end)
        elseif FAST_ROUTES[req.path] then
            local ok, herr = pcall(handle_client_inline, client, req)
            if not ok then
                io.stderr:write("ilinkd inline error: " .. tostring(herr) .. "\n")
            end
            pcall(function() client:close() end)
        else
            reap_children()
            if active_child_count() >= MAX_CHILDREN then
                send_simple_http(client, "503 Service Unavailable", '{"error":"server_busy"}', false)
                pcall(function() client:close() end)
            else
                local pid = nixio.fork()
                if pid == 0 then
                    server:close()
                    local ok, ferr = pcall(function()
                        if req.path == "/v1/files/upload-raw" then
                            dispatch_request(client, req, "{}", false)
                        else
                            local max_len = LARGE_JSON_ROUTES[req.path] and UPLOAD_B64_LIMIT or JSON_BODY_LIMIT
                            local body, _, berr = read_exact_body(client, req.rest, req.content_length, max_len)
                            if berr then
                                local status = berr == "too_large" and "413 Payload Too Large" or "400 Bad Request"
                                send_simple_http(client, status, '{"error":"' .. berr .. '"}', false)
                                return
                            end
                            dispatch_request(client, req, body, false)
                        end
                    end)
                    if not ok then
                        io.stderr:write("ilinkd worker error: " .. tostring(ferr) .. "\n")
                    end
                    pcall(function() client:close() end)
                    os.exit(0)
                elseif pid and pid > 0 then
                    active_children[pid] = true
                    client:close()
                else
                    send_simple_http(client, "503 Service Unavailable", '{"error":"fork_failed"}', false)
                    pcall(function() client:close() end)
                end
            end
        end
    end
end

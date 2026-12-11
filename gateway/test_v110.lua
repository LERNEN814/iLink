package.path = "gateway/?.lua;" .. package.path

-- Minimal stubs for host Lua environments without OpenWrt libraries.
package.preload["luci.jsonc"] = package.preload["luci.jsonc"] or function()
    return {
        stringify = function(_) return "{}" end,
        parse = function(_) return {} end,
    }
end
package.preload["luci.sys"] = package.preload["luci.sys"] or function()
    return { call = function(_) return 0 end, exec = function(_) return "" end }
end
package.preload["ubus"] = package.preload["ubus"] or function()
    return { connect = function() return { call = function() return {} end, close = function() end } end }
end
package.preload["nixio"] = package.preload["nixio"] or function()
    return {
        getpid = function() return 4321 end,
        gettimeofday = function() return 1700000000, 500000 end,
        connect = function() return nil end,
    }
end
package.preload["nixio.fs"] = package.preload["nixio.fs"] or function()
    return {
        readfile = function(_) return nil end,
        stat = function(_) return nil end,
        dir = function(_) return function() return nil end end,
    }
end

local saved_arg0 = arg[0]
arg[0] = "gateway/test_v110.lua"
local ilinkd = dofile("gateway/ilinkd.lua")
arg[0] = saved_arg0

local p, q = ilinkd.parse_target("/s?ticket=abc123")
assert(p == "/v1/files/stream" and q == "ticket=abc123", "legacy /s must map to /v1/files/stream")

local sent_parts = {}
local fake_client = {
    send = function(_, chunk)
        local take = chunk:sub(1, 3)
        sent_parts[#sent_parts + 1] = take
        return #take
    end
}
assert(ilinkd.send_all(fake_client, "abcdefg") == true)
assert(table.concat(sent_parts) == "abcdefg", "send_all must handle partial writes")

local eagain_client = {
    send = function() return nil, 11 end
}
assert(ilinkd.send_all(eagain_client, "abc") == false, "send_all must abort on EAGAIN timeout")

local dl = require "downloader"
assert(dl._classify_video_log("[download] 100% of 42.10MiB in 00:05", 1000, 1010) == "done")
assert(dl._classify_video_log("ERROR: unable to download", 1000, 1010) == "error")

local saved_arg1 = arg[1]
arg[1] = "--test-exports"
local action = assert(loadfile("gateway/rpcd/ilink-action"))()
arg[1] = saved_arg1
local cmd = action.build_watchdog_cmd(120, "/tmp/ilink-network-confirmed", "/etc/ilink/network-backups/network-prev", "/etc/config/network")
assert(cmd:find("if [ ! -f '/tmp/ilink-network-confirmed' ]; then cp '/etc/ilink/network-backups/network-prev'", 1, true))

local fn = require "fastnet"
assert(fn._bxor(0x2112, 0x35d6) == 0x14c4)
local txid = "123456789012"
local xport = fn._bxor(54321, 0x2112)
local xip1 = fn._bxor(203, 0x21)
local xip2 = fn._bxor(0, 0x12)
local xip3 = fn._bxor(113, 0xa4)
local xip4 = fn._bxor(5, 0x42)
local pkt = string.char(
    0x01, 0x01, 0x00, 24, 0x21, 0x12, 0xa4, 0x42
) .. txid .. string.char(
    0x00, 0x20, 0x00, 0x08, 0x00, 0x01, math.floor(xport / 256), xport % 256, xip1, xip2, xip3, xip4,
    0x80, 0x2c, 0x00, 0x08, 0x00, 0x01, 0x0d, 0x97, 1, 2, 3, 4
)
local stun = fn._parse_stun_response(pkt, txid)
assert(stun and stun.ip == "203.0.113.5" and stun.port == 54321, "STUN XOR-MAPPED-ADDRESS must decode")
assert(stun.otherIp == "1.2.3.4" and stun.otherPort == 3479, "STUN OTHER-ADDRESS must decode")

print("Gateway v1.1.0 regression tests: OK")

package.path = "gateway/?.lua;" .. package.path

local fake_files = {
    ["/proc/101/comm"] = "ddnstod\n",
    ["/proc/102/comm"] = "clash\n",
}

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
        readfile = function(path) return fake_files[path] end,
        stat = function(_) return nil end,
        dir = function(path)
            if path == "/proc" then
                local list = { "101", "102" }
                local idx = 0
                return function()
                    idx = idx + 1
                    return list[idx]
                end
            end
            return function() return nil end
        end,
    }
end

local saved_arg1 = arg[1]
arg[1] = "--test-exports"
local action = assert(loadfile("gateway/rpcd/ilink-action"))()
arg[1] = saved_arg1

-- 1. UPnP lease parser
local leases = action.parse_upnp_leases("TCP:8443:192.168.100.20:8443:1200:iLink\nUDP:51820:192.168.100.2:51820::wg\n")
assert(#leases == 2 and leases[1].proto == "TCP" and leases[1].extPort == "8443" and leases[1].desc == "iLink")
assert(leases[2].desc == "wg")

-- 2. X509 notAfter date parser
local ts = action.parse_x509_not_after("Jan 31 15:26:24 2027 GMT")
assert(type(ts) == "number" and ts > 1700000000)

-- 3. SMART parser handles USB bridge unsupported error gracefully
local sm = action.parse_smartctl("/dev/sda: Unknown USB bridge [0x346d:0x5678 (0x320)]\n")
assert(sm.smartSupported == false and sm.health == "UNSUPPORTED" and sm.note ~= nil)
local sm_ok = action.parse_smartctl("SMART overall-health self-assessment test result: PASSED\n194 Temperature_Celsius 0x0022 100 100 000 Old_age Always - 39 (Min/Max 20/45)\n  9 Power_On_Hours 0x0032 099 099 000 Old_age Always - 1234\n")
assert(sm_ok.smartSupported == true and sm_ok.health == "PASSED" and sm_ok.temperature == 39 and sm_ok.powerOnHours == 1234)

-- 4. Custom rules injection preserves existing comments/rules cleanly
local original = "rules:\n## existing comment\n- DOMAIN,keep.me,DIRECT\n"
local injected = action.render_custom_rules(original, { "- DOMAIN-SUFFIX,example.com,DIRECT" })
assert(injected:find("# ILINK-MANAGED-BEGIN", 1, true))
assert(injected:find("- DOMAIN-SUFFIX,example.com,DIRECT", 1, true))
assert(injected:find("- DOMAIN,keep.me,DIRECT", 1, true))
local stripped = action.render_custom_rules(injected, {})
assert(not stripped:find("# ILINK-MANAGED-BEGIN", 1, true))
assert(stripped:find("- DOMAIN,keep.me,DIRECT", 1, true))

-- 5. nft script builder skips router IP and builds valid rate limit / drop rules
local nft = action.build_nft_script({
    { ip = "192.168.100.1", policy = "block", limitMbps = 0 },
    { ip = "192.168.100.50", policy = "block", limitMbps = 0 },
    { ip = "192.168.100.60", policy = "default", limitMbps = 10 },
}, "192.168.100.1")
assert(not nft:find("192.168.100.1 ", 1, true), "must never block router LAN IP")
assert(nft:find("ip saddr 192.168.100.50 drop", 1, true))
assert(nft:find("ip saddr 192.168.100.60 limit rate over 1250 kbytes/second drop", 1, true))

-- 6. ddnstod process detection
local sysinfo = require "systeminfo"
local svcs = sysinfo.services().services
local ddnsto_ok, oc_ok = false, false
for _, item in ipairs(svcs) do
    if item.id == "ddnsto" and item.running == true then ddnsto_ok = true end
    if item.id == "openclash" and item.running == true then oc_ok = true end
end
assert(ddnsto_ok and oc_ok, "ddnstod and clash processes must both report running")

print("Gateway v1.2.0 regression tests: OK")

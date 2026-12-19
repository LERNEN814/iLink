package.path = "gateway/?.lua;" .. package.path

local fake_files = {
    ["/proc/101/comm"] = "ddnstod\n",
    ["/proc/102/comm"] = "clash\n",
    ["/etc/config/openclash"] = "config openclash 'config'\n\toption enable '1'\nconfig config_subscribe\n\toption name 'ocsub'\n\toption address 'https://oc.example/sub'\n",
}
local fake_stats = {
    ["/etc/init.d/openclash"] = { type = "reg" },
}
local proc_list = { "101", "102" }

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
        stat = function(path) return fake_stats[path] end,
        dir = function(path)
            if path == "/proc" then
                local idx = 0
                return function()
                    idx = idx + 1
                    return proc_list[idx]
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
assert(action.proxy_cfg().backend == "openclash")
assert(action.subscription_url("ocsub") == "https://oc.example/sub")

-- 7. Retuor dual-backend detection, subscription lookup, and stopped state
fake_stats["/etc/init.d/retuor"] = { type = "reg" }
fake_files["/etc/config/retuor"] = "config retuor 'main'\n\toption enabled '1'\nconfig subscription\n\toption name 'rsub'\n\toption url 'https://retuor.example/sub'\n"
fake_files["/etc/config/openclash"] = "config openclash 'config'\n\toption enable '0'\n"
fake_files["/proc/102/comm"] = "mihomo\n"
local r_cfg = action.proxy_cfg()
assert(r_cfg.backend == "retuor" and r_cfg.config_dir == "/etc/retuor/config")
assert(r_cfg.custom_rules == "/etc/retuor/custom/rules.list" and r_cfg.log_file == "/tmp/retuor.log")
assert(action.subscription_url("rsub") == "https://retuor.example/sub")
local r_svcs = sysinfo.services().services
local retuor_up = false
for _, item in ipairs(r_svcs) do
    if item.id == "openclash" and item.label == "Retuor" and item.running == true then retuor_up = true end
end
assert(retuor_up, "mihomo process must report Retuor running")
fake_files["/proc/102/comm"] = "concord\n"
local r_cc = sysinfo.services().services
local concord_up = false
for _, item in ipairs(r_cc) do
    if item.id == "openclash" and item.label == "Retuor" and item.running == true then concord_up = true end
end
assert(concord_up, "concord process must report Retuor running")
fake_stats["/etc/retuor/core/mihomo"] = { type = "reg" }
fake_stats["/etc/retuor/core/concord"] = { type = "reg" }
fake_files["/etc/config/retuor"] = "config retuor 'main'\n\toption enabled '1'\n\toption core_type 'concord'\nconfig subscription\n\toption name 'rsub'\n\toption url 'https://retuor.example/sub'\n"
fake_files["/proc/102/cmdline"] = "/etc/retuor/core/concord\0run\0"
local c_type, c_run, c_inst = action.retuor_core_state()
assert(c_type == "concord" and c_run == "concord" and #c_inst == 2)
proc_list = { "101" }
local r_stopped = sysinfo.services().services
local retuor_down = false
for _, item in ipairs(r_stopped) do
    if item.id == "openclash" and item.label == "Retuor" and item.running == false then retuor_down = true end
end
assert(retuor_down, "stopped Retuor must keep Retuor label and report running=false")

print("Gateway v1.2.0 & Retuor dual-backend regression tests: OK")

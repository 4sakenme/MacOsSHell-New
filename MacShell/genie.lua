-- Genie (hyprglass) & Native C++ Stage Manager plugin loader for MacShell
local HOME = os.getenv("HOME") or ""

local function load_first(paths)
    for _, p in ipairs(paths) do
        local f = io.open(p, "r")
        if f then
            f:close()
            pcall(hl.plugin.load, p)
            return true
        end
    end
    return false
end

load_first({
    HOME .. "/.config/hypr/plugins/hyprglass.so",
    HOME .. "/.local/lib/hyprglass.so",
})

load_first({
    HOME .. "/.config/hypr/plugins/libmacnux_stage.so",
    HOME .. "/.local/lib/libmacnux_stage.so",
})

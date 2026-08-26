require "XNP_PZ_DistanceRunner/XNP_DR_Constants"

local Core = XNP_PZ_DistanceRunner
local Notice = { shown = false }

function Notice.Update(player)
    if Notice.shown or not player then return false end
    local isTest = Core.Constants.IsLocalTestChannel
        and Core.Constants.IsLocalTestChannel()
    local text = isTest and "XNP B42.20 test build loaded."
        or "XNP B42.20 stable build loaded."
    if type(getText) == "function" then
        local key = isTest and "UI_XNPTestBuildNotice"
            or "UI_XNPStableBuildNotice"
        local ok, value = pcall(getText, key)
        if ok and value and value ~= key then
            text = tostring(value)
        end
    end
    if type(player.setHaloNote) == "function" then
        local ok = pcall(function()
            player:setHaloNote(text, 255, 210, 80, 240)
        end)
        if not ok then return false end
    end
    Notice.shown = true
    print("[XNP " .. (isTest and "TEST" or "STABLE")
        .. " BUILD] one_time_notice=true"
        .. " BUILD_MARKER=" .. tostring(Core.Constants.BUILD_ID))
    return true
end

Core.TestBuildNotice = Notice
return Notice

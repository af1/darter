-- Run from the repository root with lua lightroom-plugin/tests/adjustments.lua.
package.path = "lightroom-plugin/Darter.lrdevplugin/?.lua;" .. package.path

local traces, warnings, reads = 0, 0, 0
local logger = {
    enable = function(_, target) assert(target == "logfile") end,
    tracef = function() traces = traces + 1 end,
    warnf = function() warnings = warnings + 1 end,
}
local relative, current, result
local sdk = {
    LrLogger = function() return logger end,
    LrApplicationView = { getCurrentModuleName = function() return "develop" end },
    LrTasks = { startAsyncTask = function(task) task() end },
    LrDevelopController = {
        getSelectedTool = function() return "loupe" end,
        setMultipleAdjustmentThreshold = function() end,
        getValue = function() return current end,
        getRange = function(param)
            reads = reads + 1
            if param == "Temperature" and not relative then return 2000, 50000 end
            if param == "Tint" and not relative then return -150, 150 end
            return -100, 100
        end,
        setValue = function(_, value) result = value end,
    },
}
function import(name) return sdk[name] or {} end

local handle = require("URLHandler").URLHandler
local function check(param, useRelative, start, expected, expectedReads)
    current, relative, result, reads = start, useRelative, nil, 0
    handle("lightroom://test?name=" .. param .. "&delta=100&reldelta=3")
    assert(result == expected, param .. " wrong value")
    assert(reads == expectedReads, param .. " wrong range count")
end

check("Temperature", false, 5300, 5400, 1)
check("Temperature", true, 25, 28, 1)
check("Temperature", true, 99, 100, 1)
check("Temperature", false, 49950, 50000, 1)
check("Tint", false, 5, 105, 2)
check("Tint", true, 5, 8, 2)
assert(traces == 0 and warnings == 0)
handle("lightroom://test?name=Temperature")
assert(warnings == 1)
require("Logger").traceEnabled = true
check("Temperature", true, 0, 3, 1)
assert(traces == 2)
print("White balance, clamping, range counts and logging passed")

-- Simulate the SDK and capture the actual wire format without touching a catalog.
local path = os.tmpname()
sdk.LrPathUtils = {
    getStandardFilePath = function() return "/tmp" end,
    child = function() return path end,
}
local function request(query)
    handle("lightroom://test?" .. query .. "&request=ABCD%3A1")
    local file = assert(io.open(path, "r"))
    local line = file:read("*a")
    file:close()
    return line
end
local controller = sdk.LrDevelopController
local resetParam
controller.resetToDefault = function(param)
    resetParam = param
    current = 5200
end
controller.setValue = function(param, value)
    result = param
    current = math.floor(value)
end
relative, current, result = false, 5450, nil
assert(request("action=readSlider&name=Temperature") == "ABCD:1\tTemperature\t5450\t2000\t50000\n")
assert(not resetParam and not result)
assert(request("action=resetSlider&name=Temperature") == "ABCD:1\tTemperature\t5200\t2000\t50000\n")
assert(resetParam == "Temperature" and not result)
for _, name in ipairs({"Whites", "Blacks", "Vibrance", "Texture", "Clarity", "Dehaze"}) do
    current = 0
    assert(request("name=" .. name .. "&delta=3.5") == "ABCD:1\t" .. name .. "\t3\t-100\t100\n")
    assert(result == name)
end
current = 1
assert(request("action=readSlider&name=CropAngle") == "ABCD:1\tstraightenAngle\t1\t-100\t100\n")
print("Readback, reset and new slider mappings passed")

local tool, selected = "masking", "mask-1"
controller.getSelectedTool = function() return tool end
controller.selectTool = function(name) tool = name end
controller.getSelectedMask = function() return selected end
current = 0
assert(request("name=Exposure&delta=1") == "ABCD:1\tlocal_Exposure\t1\t-100\t100\n")
assert(result == "local_Exposure")
request("name=Temperature&delta=100&reldelta=3")
assert(result == "local_Temperature" and current == 4)
request("action=resetSlider&name=Tint")
assert(resetParam == "local_Tint")
result = nil
request("name=Vibrance&delta=1")
request("name=ZoomCrop&delta=5")
assert(not result and tool == "masking")
selected = nil
request("name=Exposure&delta=1")
assert(not result)
tool = "loupe"
local crop = { CropLeft = 0.1, CropRight = 0.7, CropTop = 0.2, CropBottom = 0.6 }
controller.getValue = function(key) return crop[key] end
controller.setValue = function(key, value) crop[key] = value end
local function near(a, b) assert(math.abs(a-b) < 0.000001) end
local function verify()
    near((crop.CropLeft + crop.CropRight) / 2, 0.4)
    near((crop.CropTop + crop.CropBottom) / 2, 0.4)
    near((crop.CropRight - crop.CropLeft) / (crop.CropBottom - crop.CropTop), 1.5)
end
request("action=readSlider&name=ZoomCrop")
assert(tool == "loupe")
request("name=ZoomCrop&delta=5")
assert(crop.CropLeft > 0.1 and tool == "crop")
verify()
request("name=ZoomCrop&delta=-5")
near(crop.CropLeft, 0.1)
verify()
request("name=ZoomCrop&delta=500")
verify()
request("action=resetSlider&name=ZoomCrop")
near(crop.CropLeft, 0)
verify()
os.remove(path)
print("Local mask routing, reset, unsupported controls and centered crop zoom passed")

local controller = import 'LrDevelopController'
local edges = { "CropLeft", "CropTop", "CropRight", "CropBottom" }

-- Keep the center and shape fixed. Zero zoom is the largest frame of
-- this shape that fits around the same center, including off-center crops.
local function readFrame()
    local frame = {}
    for i, key in ipairs(edges) do
        local value = controller.getValue(key)
        if type(value) ~= "number" or not (value >= 0 and value <= 1) then return nil end
        frame[i] = value
    end
    local x, y = (frame[1] + frame[3]) / 2, (frame[2] + frame[4]) / 2
    local w, h = x - frame[1], y - frame[2]
    if w <= 0 or h <= 0 then return nil end
    local limit = math.min(x / w, (1 - x) / w, y / h, (1 - y) / h)
    return frame, x, y, w, h, limit
end

local function zoom(delta, action)
    local frame, x, y, w, h, limit = readFrame()
    if not frame then return nil end
    local current = 100 * (1 - 1 / limit)
    if action == "readSlider" then return current end
    local target = action == "resetSlider" and 0 or math.max(0, math.min(95, current + delta))
    if math.abs(current - target) < 0.000001 then return current end
    local scale = limit * (1 - target / 100)
    local nextFrame = { x - w * scale, y - h * scale, x + w * scale, y + h * scale }
    local ok, err = pcall(function()
        for i, key in ipairs(edges) do
            controller.setValue(key, math.max(0, math.min(1, nextFrame[i])))
        end
    end)
    if not ok then
        for i, key in ipairs(edges) do pcall(controller.setValue, key, frame[i]) end
        error(err)
    end
    -- Lightroom may constrain a rotated crop. Report the actual frame.
    local actual, _, _, _, _, actualLimit = readFrame()
    if actual then return 100 * (1 - 1 / actualLimit) end
end

return zoom

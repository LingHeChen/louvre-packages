--!strict
local statekit = require("statekit")

local samples = {
    { id = "A-101", area = "华东", product = "山野茶礼盒", vendor = "苏州 · 澄湾纸品", units = 36, checked = true },
    { id = "A-102", area = "华东", product = "雾蓝帆布袋", vendor = "杭州 · 南枝织造", units = 20, checked = false },
    { id = "A-103", area = "华南", product = "月相桌历", vendor = "广州 · 岭南印务", units = 80, checked = false },
    { id = "A-104", area = "华东", product = "陶瓷咖啡杯", vendor = "景德镇 · 见山陶社", units = 24, checked = false },
    { id = "A-105", area = "华南", product = "铜质书签", vendor = "佛山 · 观澜金工", units = 50, checked = true },
}
local byId = {}
local initial: {[string]: boolean} = {}
local blank: {[string]: string} = {}
for _, row in ipairs(samples) do
    byId[row.id] = row
    initial[row.id], blank[row.id] = row.checked, ""
end

local function validMap(values: any, expected: string): boolean
    for id in pairs(byId) do
        if type(values[id]) ~= expected then return false end
    end
    for id in pairs(values) do
        if not byId[id] then return false end
    end
    return true
end

return statekit.define("samples", function(s: statekit.Context)
    local area = s:state("area", "全部", function(a: string)
        return a == "全部" or a == "华东" or a == "华南"
    end)
    local selected = s:state("selected", "", function(id: string) return id == "" or byId[id] ~= nil end)
    local marks = s:state("marks", initial, function(v: {[string]: boolean}) return validMap(v, "boolean") end)
    local notes = s:state("notes", blank, function(v: {[string]: string}) return validMap(v, "string") end)
    local visible = s:computed(function()
        local rows = {}
        for _, item in ipairs(samples) do
            if area:get() == "全部" or item.area == area:get() then table.insert(rows, item) end
        end
        return rows
    end)
    local summary = s:computed(function()
        local done = 0
        for _, item in ipairs(visible:get()) do
            if marks:get()[item.id] then done += 1 end
        end
        return string.format("%s  ·  已复核 %d / %d", area:get(), done, #visible:get())
    end)
    return {
        area = area, selected = selected, summary = summary, visible = visible,
        item = function(id: string) return assert(byId[id], "未知样品") end,
        checked = function(id: string) return marks:get()[id] end,
        note = function(id: string) return notes:get()[id] end,
        checkModel = function(id: string)
            return {
                get = function() return marks:get()[id] end,
                set = function(_: any, value: boolean)
                    local copy = table.clone(marks:get())
                    copy[id] = value
                    marks:set(copy)
                end,
            }
        end,
        annotate = function(id: string, text: string)
            local copy = table.clone(notes:get())
            copy[id] = text
            notes:set(copy)
        end,
    }
end)

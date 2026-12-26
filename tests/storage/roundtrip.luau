--!strict
local app, env, ui = require("app"), require("env"), require("ui")
local kit, disk = require("statekit"), require("store")
local use = require("./samples")
local orders = use()
local prefs = kit.persist(orders, disk, {
    key = "recovery", version = 2, fields = { "area", "marks", "notes" },
})
local function probe()
    local step = assert(env.get("MODE"))
    if step == "save" then
        assert(not await(prefs:load()))
        orders:patch({ area = "华东", selected = "A-102" })
        orders.checkModel("A-102"):set(true)
        orders.annotate("A-102", "改用棉线。")
        assert(await(prefs:save()))
    elseif step == "load" then
        assert(orders.area:get() == "全部" and await(prefs:load()))
        assert(orders.summary:get() == "华东  ·  已复核 2 / 3")
        assert(orders.note("A-102") == "改用棉线。" and orders.selected:get() == "")
    elseif step == "clear" then
        assert(await(prefs:load()) and await(prefs:clear()))
        assert(orders.checked("A-102"))
    else
        assert(step == "empty" and not await(prefs:load()) and not orders.checked("A-102"))
    end
    assert(await(disk.set("completed", step)))
end

return ui.app {
    title = "进度恢复验证",
    root = ui.component {
        key = "store",
        onMount = function()
            if env.isPreview then return end
            async(function()
                local ok, problem = pcall(probe)
                if not ok then print("STORAGE ERROR", tostring(problem)) end
                app.quit()
            end)
        end,
        render = function() return ui.Text { text = "验证本地进度" } end,
    },
}

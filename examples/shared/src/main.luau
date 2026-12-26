--!strict
local ui, router = require("ui"), require("router")
local kit, icons = require("kit"), require("icons")
local statekit, storage = require("statekit"), require("store")
local task = require("task")
local useSamples = require("./samples")

ui.theme {
    mode = "light", background = "#F5F5F1", surface = "#FFFFFF", soft = "#EAF0EB",
    accent = "#225D49", hover = "#164B39", pressed = "#123E30", text = "#18362E",
    muted = "#5D6F68", border = "#DFE6E1", focus = "#CD7539",
}

local workspace = statekit.scope("review")
local model = useSamples(workspace)
local disk = statekit.persist(model, storage, { key = "review", version = 1 })
local status = ui.state("仅保留在当前窗口")
model:subscribe(function() status:set("有未保存的修改") end)

local function sync(save: boolean)
    async(function()
        local version = model:revision()
        local ok, result = pcall(function()
            if save then return await(disk:save()) end
            return await(disk:load())
        end)
        if not ok then
            status:set("读写失败，请重试")
        elseif result and save then
            status:set(if version == model:revision() then "已保存到本机" else "已保存之前的版本")
        elseif result then
            -- Let the subscription for the restored snapshot run first.
            local restored = model:revision()
            await(task.nextTick())
            if model:revision() == restored then status:set("已恢复本机进度") end
        else
            status:set(if save then "保存失败" else "未恢复，暂无进度或内容已更改")
        end
    end)
end

local function heading(text: string)
    return ui.Text { text = text, style = { font_size = 24, font_weight = 700, color = "$text" } }
end

local list = router.page {
    title = "打样复核",
    setup = function(ctx)
        local desk = useSamples(ctx.data.workspace)
        local tabs: ui.Props = { gap = 5, style = { align_items = "center" } }
        for index, name in ipairs({ "全部", "华东", "华南" }) do
            table.insert(tabs, ui.Tab {
                id = "area." .. index, text = name,
                checked = ui.binding(function() return desk.area:get() == name end),
                onClick = function() desk:patch({ area = name, selected = "" }) end,
            })
        end
        table.insert(tabs, ui.Spacer())
        table.insert(tabs, ui.Text { id = "summary", text = desk.summary, style = { color = "$muted" } })

        local rows = ui.binding(function()
            local column: ui.Props = { gap = 8 }
            for _, item in ipairs(desk.visible:get()) do
                local id = item.id
                local highlighted = ui.binding(function()
                    return if desk.selected:get() == id then "$accent" else "$border"
                end)
                table.insert(column, ui.Row {
                    gap = 16,
                    style = { padding = 14, border_radius = 12, border_width = 1, border_color = highlighted,
                        background = "$surface", align_items = "center" },
                    ui.Text { text = id, style = { width = 62, color = "$muted", font_size = 14 } },
                    ui.Column { gap = 4, style = { width = 216 },
                        ui.Text { text = item.product, style = { font_size = 16, font_weight = 600 } },
                        ui.Text { text = item.vendor, style = { font_size = 13, color = "$muted" } },
                    },
                    ui.Text { text = item.area, style = { color = "$muted" } },
                    ui.Text { text = tostring(item.units) .. " 件", style = { width = 62 } },
                    ui.Spacer(),
                    ui.Text { id = "mark." .. id, text = ui.binding(function()
                        return if desk.checked(id) then "已复核" else "待复核"
                    end), style = { font_size = 14, font_weight = 600, color = ui.binding(function()
                        return if desk.checked(id) then "$accent" else "#9C541C"
                    end) } },
                    kit.Button { id = "open." .. id, label = "查看" .. item.product, variant = "quiet",
                        icon = icons.right { size = 18 }, text = "详情", disabled = disk.busy,
                        onClick = function()
                            desk.selected:set(id)
                            ctx.router:go("detail", { id = id })
                        end },
                })
            end
            return ui.Column(column)
        end)
        return ui.Column {
            gap = 18, style = { padding = 26, background = "$background", grow = true },
            ui.Row { gap = 10, style = { align_items = "center" },
                heading("打样复核"), ui.Spacer(),
                kit.Button { id = "reset", variant = "quiet", text = "重置", disabled = disk.busy,
                    onClick = function() desk:reset() end },
                kit.Button { id = "restore", variant = "secondary", text = "恢复进度", disabled = disk.busy,
                    onClick = function() sync(false) end },
                kit.Button { id = "save", text = "保存进度", shortcut = "mod+s", disabled = disk.busy,
                    icon = icons.save { size = 16, color = "$onAccent" }, onClick = function() sync(true) end },
            },
            ui.Row(tabs), ui.Scroll { style = { grow = true }, rows },
            ui.Row { gap = 10,
                ui.Text { id = "selection", text = ui.binding(function()
                    local id = desk.selected:get()
                    return if id == "" then "样品清单" else "最近查看  " .. id
                end), style = { color = "$muted", font_size = 13 } },
                ui.Spacer(), ui.Text { id = "status", text = status, style = { color = "$muted", font_size = 13 } },
            },
        }
    end,
}

local detail = router.page {
    title = "样品详情",
    setup = function(ctx)
        local desk = useSamples(ctx.data.workspace)
        local id = ctx.params.id :: string
        local item = desk.item(id)
        return ui.Column {
            gap = 20, style = { padding = 26, background = "$background", grow = true },
            ui.Row { gap = 16, style = { align_items = "center" },
                kit.Button { id = "back", text = "返回清单", variant = "secondary", icon = icons.left { size = 16 },
                    onClick = function() ctx.router:back() end },
                ui.Spacer(), ui.Text { text = desk.summary, style = { color = "$muted" } },
            },
            kit.Section { title = id .. "   /   " .. item.area, gap = 16,
                heading(item.product),
                ui.Text { text = item.vendor .. "   ·   " .. item.units .. " 件", style = { color = "$muted" } },
                ui.Divider(),
                kit.Setting { title = "已完成复核", description = "返回清单后可保存本次修改",
                    control = ui.Toggle { id = "done", label = "已复核", model = desk.checkModel(id) } },
                ui.Text { text = "复核备注", style = { font_weight = 600 } },
                ui.TextArea { id = "note", label = "复核备注", placeholder = "记录尺寸、颜色或需要跟进的事项",
                    value = ui.binding(function() return desk.note(id) end), style = { height = 158 },
                    onChange = function(value) desk.annotate(id, value) end },
            },
        }
    end,
}

return ui.app {
    title = "打样复核", width = 810, height = 664,
    initial = "list", data = { workspace = workspace },
    routes = {
        router.route { name = "list", path = "/", page = list },
        router.route { name = "detail", path = "/samples/:id", params = { id = "string" }, page = detail },
    },
}

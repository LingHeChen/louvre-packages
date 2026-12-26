--!strict
local ui, dialog = require("ui"), require("dialog")
local grid, kit, icons = require("datagrid"), require("kit"), require("icons")
local xlsx = require("xlsx")
local history = require("history")
local charts = require("charts")
local edits = ui.state(nil :: history.History<number>?)
local views: {[number]:grid.Bookmark} = {}
ui.theme{mode="light",background="#F3F5F9",surface="#FFFFFF",text="#172639",muted="#526781",
    accent="#135B66",hover="#104E58",pressed="#10464B",soft="#DDEFEF",border="#D7E1E8",focus="#0D777A"}
local file, output, filter = ui.state(""), ui.state(""), ui.state("")
local status, busy = ui.state("正在加载示例"), ui.state(false)
local current = ui.state("示例工作簿")
local preview = ui.state(nil :: xlsx.Preview?)
local active: xlsx.Book? = nil
local function book(): xlsx.Book
    return assert(active, "请先打开工作簿")
end
local function options(q:grid.Query): xlsx.View
    local view: xlsx.View = {columns=4,header=true,totalColumn=4,sort=q.sort,descending=q.descending}
    if q.filter ~= "" then view.filter = {column=2, value=q.filter} end
    return view
end
local function load(q:grid.Query)
    return async(function():grid.Page
        local window: any = options(q)
        window.offset, window.limit = q.offset, q.limit
        local page = await(book():page(window))
        return {rows=page.rows,total=page.total,summary=page.summary}
    end)
end
local orders = grid.new{columns={
    {title="订单编号",width=214},{title="区域",width=200},{title="商品",width=225},{title="金额（元）",width=195},
}, pageSize=100, load=load}
local disabled = ui.binding(function() return busy:get() or orders.busy:get() end)
local function run(message:string, work:()->string)
    if busy:get() or orders.busy:get() then return end
    busy:set(true)
    status:set(message)
    async(function()
        local ok, result = pcall(work)
        status:set(if ok then result else "未完成 · " .. tostring(result))
        busy:set(false)
    end)
end
local function refresh()
    if not await(orders:refresh()) then error(orders.failure:get() or "加载已取消",0) end
end
local function install(nextBook:xlsx.Book, title:string)
    local old = active
    local baseline = await(nextBook:snapshot())
    local previous = edits:get()
    if previous then previous:dispose() end
    edits:set(history.new(baseline,{
        limit=4,
        restore=function(version:number) await(nextBook:restore(version)) end,
        release=function(version:number)
            views[version]=nil
            nextBook:forget(version)
        end,
    }))
    active = nextBook
    preview:set(nil)
    filter:set("")
    current:set(title)
    orders:reset()
    if old then await(old:close()) end
    refresh()
end
local function sample():string
    local demo = await(xlsx.create())
    local data:{{string|number}} = {{"订单编号","区域","商品","金额"}}
    local cities = {"华东","华南","华北","西部"}
    local items = {"亚麻笔记本","旅行手账","桌面收纳盘","不锈钢随行杯","水洗牛皮纸袋"}
    for i=1,24 do
        table.insert(data,{string.format("QB-%05d", (i-1)%20+1),cities[(i-1)%4+1],items[(i-1)%5+1],(i*311)%690+50})
    end
    await(demo:write({values=data}))
    install(demo, "示例工作簿")
    return "示例已就绪"
end
local function open()
    run("正在打开", function()
        local path = file:get()
        if path == "" then path = await(dialog.open({label="选择订单工作簿"})) or "" end
        if path == "" then return "已取消" end
        file:set(path)
        local nextBook = await(xlsx.open(path))
        install(nextBook, nextBook.sheets[1].name)
        return "工作簿已打开"
    end)
end
local function dedup()
    run("正在核对全表",function()
        local p = await(xlsx.clean.preview(book(), {operation="deduplicate",keys={1}}))
        preview:set(p)
        return string.format("全表 %d 行 · %d 组重复 · 将移除 %d 行",p.rows,p.groups,p.affected)
    end)
end
local function apply()
    run("正在去重",function()
        local p = assert(preview:get())
        if p.needsConfirmation and not await(dialog.confirm("可能改动已有公式，继续去重？")) then return "已取消" end
        local journal = assert(edits:get())
        views[assert(journal.current:get())] = orders:bookmark()
        await(xlsx.clean.apply(book(),p.token,p.needsConfirmation))
        preview:set(nil)
        journal:push(await(book():snapshot()))
        orders:select(nil)
        refresh()
        return string.format("已移除 %d 行 · 源文件未改动",p.affected)
    end)
end
local function travel(undo:boolean)
    run("正在恢复版本",function()
        local journal = assert(edits:get())
        views[assert(journal.current:get())] = orders:bookmark()
        local changed = if undo then await(journal:undo()) else await(journal:redo())
        assert(changed, "没有可用版本")
        preview:set(nil)
        local saved = assert(views[assert(journal.current:get())])
        filter:set(saved.filter)
        if not await(orders:restore(saved)) then
            local problem=orders.failure:get()
            orders:reset()
            error(problem or "版本已恢复，请重新查询",0)
        end
        return if undo then "已撤销去重" else "已重做去重"
    end)
end
local function unavailable(undo:boolean)
    return ui.binding(function():boolean
        local journal = edits:get()
        if not journal or busy:get() or orders.busy:get() then return true end
        return if undo then not journal.canUndo:get() else not journal.canRedo:get()
    end)
end
local function trend()
    local values:{number}={}
    for _,row in ipairs(orders.view:get().rows) do
        local n = tonumber((row.cells[4]:gsub(",", "")))
        if n and math.abs(n)<math.huge then table.insert(values,n) end
    end
    return charts.Sparkline{values=values,label="本页金额走势",id="trend",width=106,height=30,empty=""}
end
local function export()
    run("正在导出",function()
        local path = output:get()
        if path == "" then path = await(dialog.save({name="订单明细.xlsx"})) or "" end
        if path == "" then return "已取消" end
        output:set(path)
        local result = await(book():export(path, options(orders.view:get().spec)))
        return string.format("已导出 %d 行",result.total)
    end)
end
local function search() if not busy:get() then orders:search(filter:get()) end end
return ui.app{title="订单核对台",width=960,height=740,
    root=ui.component{key="workbook", onMount=function() run("正在加载示例",sample) end,
        onUnmount=function()
            orders:cancel()
            if active then active:close() end
        end,
        render=function()
            return ui.Column{gap=14,style={grow=true,padding=24,background="$background"},
                kit.Toolbar{title="订单核对台",
                    ui.Input{id="file",model=file,label="工作簿路径",placeholder="选择 XLSX、CSV 或粘贴绝对路径",style={width=350},onSubmit=open},
                    kit.Button{id="browse",text="选取",variant="secondary",disabled=disabled,onClick=function()
                        file:set("")
                        open()
                    end},
                    kit.Button{id="open",text="打开",disabled=disabled,onClick=open},
                },
                ui.Row{gap=12,style={align_items="center"},
                    icons.grid(),ui.Text{id="sheet",text=current,style={font_weight=600}},
                    ui.Text{id="summary",text=ui.binding(function()
                        return string.format("合计   ¥ %.2f",orders.view:get().summary or 0) end),style={font_size=19,font_weight=600}},
                    ui.binding(trend),
                    ui.Spacer(),
                    ui.Input{id="filter",label="区域",model=filter,placeholder="筛选区域",style={width=150},onSubmit=search},
                    kit.Button{id="search",text="筛选",variant="secondary",disabled=disabled,onClick=search},
                    kit.Button{id="sort",text=ui.binding(function()
                        return if orders.view:get().spec.descending then "金额 ↓" else "金额 ↑" end),
                        variant="secondary",disabled=disabled,onClick=function()
                            orders:sort(4,not orders.view:get().spec.descending)
                        end},
                },
                grid.View{id="orders",model=orders,label="订单明细",height=388,rowHeight=32,disabled=busy},
                ui.Row{gap=8,style={align_items="center"},
                    kit.Button{id="preview",text="预览全表去重",variant="secondary",disabled=disabled,onClick=dedup},
                    kit.Button{id="apply",text="确认去重",disabled=ui.binding(function()
                        local p=preview:get()
                        return busy:get() or orders.busy:get() or not p or p.affected==0
                    end),onClick=apply},
                    kit.Button{id="undo",label="撤销去重",icon=icons.undo(),variant="secondary",
                        disabled=unavailable(true),onClick=function() travel(true) end},
                    kit.Button{id="redo",label="重做去重",icon=icons.redo(),variant="secondary",
                        disabled=unavailable(false),onClick=function() travel(false) end},
                    ui.Spacer(),
                    ui.Text{id="selected",text=ui.binding(function()
                        local i=orders.selected:get()
                        return if i>0 then orders.view:get().rows[i].cells[1] else "按订单编号保留首行"
                    end),style={font_size=13,color="$muted"}},
                },
                ui.Row{gap=10,style={align_items="center"},
                    ui.Text{id="status",text=status,style={font_size=13,color="$muted",grow=true,wrap=true}},
                    ui.Input{id="output",label="新文件路径",model=output,placeholder="另存为新工作簿",style={width=242}},
                    kit.Button{id="export",text="导出筛选结果",disabled=disabled,onClick=export},
                },
            }
        end,
    },
}

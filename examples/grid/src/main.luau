--!strict
local ui,task=require("ui"),require("task")
local sqlite=require("sqlite")
local grid,kit=require("datagrid"),require("kit")
local db=sqlite.open(":memory:")
db:execute("CREATE TABLE orders(id INTEGER PRIMARY KEY, region TEXT, sku TEXT, amount INTEGER)")
db:execute([[
    WITH RECURSIVE data(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM data WHERE i<50000)
    INSERT INTO orders
        SELECT i, CASE i%4 WHEN 0 THEN '华东' WHEN 1 THEN '华南' WHEN 2 THEN '华北' ELSE '西部' END,
               printf('A-%04d',i%1729), ((i*311)%10000)+1000 FROM data
]])
local sql=task.wrap(db.queryAsync,db)
local filter=ui.state("")
local descending=ui.state(false)
local function load(spec:grid.Query)
    return async(function():grid.Page
        local columns={"id","region","sku","amount"}
        local order=columns[spec.sort or 1]..(if spec.descending then " DESC" else " ASC")..",id ASC"
        local where=" FROM orders WHERE instr(region,?)>0 OR instr(sku,?)>0"
        local data=await(sql("SELECT count(*) AS n,coalesce(sum(amount),0) AS cents"..where,{spec.filter,spec.filter}))
        local values=await(sql("SELECT id,region,sku,amount"..where.." ORDER BY "..order.." LIMIT ? OFFSET ?",
            {spec.filter,spec.filter,spec.limit,spec.offset}))
        local rows:{grid.Row}={}
        for i=1,#values do
            local row=values[i]
            local key=string.format("ORD-%05d",row.id)
            table.insert(rows,{key=key,cells={key,row.region,row.sku,string.format("%.2f",row.amount/100)}})
        end
        return {total=data[1].n,summary=data[1].cents,rows=rows}
    end)
end
local orders=grid.new{pageSize=100,load=load,columns={
    {title="订单编号",width=205},{title="区域",width=165},
    {title="商品",width=165},{title="金额（元）",width=165},
}}
local function search() orders:search(filter:get()) end
local function reverse()
    descending:set(not descending:get())
    orders:sort(1,descending:get())
end
return ui.app{title="订单浏览器",width=820,height=640,
    root=ui.component{key="orders",onMount=function() orders:refresh() end,
        onUnmount=function() orders:cancel(); db:close() end,
        render=function()
            return ui.Column{gap=14,style={padding=24,grow=true,background="$background"},
                kit.Toolbar{title="订单明细",
                    ui.Input{id="filter",label="区域或商品",placeholder="区域或商品",model=filter,style={width=180},
                        onSubmit=function() search() end},
                    kit.Button{id="search",text="筛选",onClick=search},
                    kit.Button{id="order",text=ui.binding(function()
                        return if descending:get() then "编号 ↓" else "编号 ↑" end),variant="secondary",onClick=reverse},
                },
                ui.Row{style={align_items="center"},
                    ui.Text{id="summary",style={font_weight=600,font_size=16},text=ui.binding(function()
                        return string.format("订单总额   ¥ %.2f",(orders.view:get().summary or 0)/100) end)},
                    ui.Spacer(),
                    ui.Text{id="selected",style={color="$muted"},text=ui.binding(function()
                        return orders.selection:get() or "未选择" end)},
                },
                grid.View{id="orders",model=orders,height=388,label="订单列表"},
            }
        end,
    },
}

--!strict
local ui=require("ui")
local treeview=require("treeview")
local grid=require("datagrid")
local files=require("filekit")
local charts=require("charts")

local function new()
    local scan=ui.state(nil::files.Snapshot?)
    local parent=ui.state(nil::files.Entry?)
    local largest=ui.state(false)
    local keyword=ui.state("")
    local function source():files.Snapshot return assert(scan:get(),"请先扫描目录") end
    local function folder():files.Entry return assert(parent:get(),"请先选择目录") end
    local function item(entry:files.Entry):treeview.Entry
        return {key=entry.key,label=entry.name,branch=entry.children>0,data=entry,detail=files.size(entry.bytes)}
    end
    local function load(q:grid.Query)
        return async(function():grid.Page
            local spec:files.Query={offset=q.offset,limit=q.limit,search=q.filter}
            local page=if largest:get() then await(source():largest(spec)) else await(source():children(folder().key,spec))
            local rows:{grid.Row}={}
            for _,entry in ipairs(page.entries) do
                table.insert(rows,{key=entry.key,cells={entry.name,if entry.directory then "文件夹" else "文件",files.size(entry.bytes)}})
            end
            return {total=page.total,rows=rows,summary=page.entries}
        end)
    end
    local list=grid.new{columns={{title="名称",width=310},{title="类型",width=106},{title="大小",width=134}},
        pageSize=100,load=load}
    local function jump(entry:files.Entry,all:boolean)
        parent:set(entry)
        largest:set(all)
        keyword:set("")
        list:reset()
        list:refresh()
    end
    local tree=treeview.new{
        roots={},
        load=function(entry)
            return async(function():{treeview.Entry}
                local entries:{treeview.Entry}={}
                local view=source()
                repeat
                    local result=await(view:children(entry.key,{offset=#entries,limit=200,directoriesOnly=true}))
                    for _,node in ipairs(result.entries) do table.insert(entries,item(node)) end
                    if #entries>=result.total then break end
                    assert(#entries<8000,"目录太多，请选择较小的目录")
                until false
                return entries
            end)
        end,
        onSelect=function(entry) jump(entry.data,false) end,
    }
    local function install(data:files.Snapshot)
        local old=scan:get()
        scan:set(data)
        tree:reset({item(data.root)})
        tree:select(data.root.key)
        if data.root.children>0 then tree:expand(data.root.key) end
        if old then old:close() end
    end
    local function selected():files.Entry?
        local index=list.selected:get()
        return if index>0 then list.view:get().summary[index] else nil
    end
    local function plot()
        local values:{number}={}
        local items=list.view:get().summary or {}
        for i=1,math.min(18,#items) do table.insert(values,items[i].bytes) end
        return charts.Bar{label="本页前十八项的大小",values=values,color="$accent",width=140,height=40,empty=""}
    end
    local function dispose()
        tree:dispose()
        list:cancel()
        local view=scan:get()
        if view then view:close() end
    end
    return {tree=tree,list=list,scan=scan,keyword=keyword,selected=selected,plot=plot,
        install=install,dispose=dispose,largest=largest,
        title=ui.binding(function()
            local dir=parent:get()
            if not dir then return "目录内容" end
            return if largest:get() then "全部文件" else dir.name
        end),
        toggle=function() jump(folder(),not largest:get()) end}
end
return {new=new}

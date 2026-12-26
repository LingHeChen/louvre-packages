--!strict
local ui,task = require("@sdk/ui"),require("@sdk/task")
type Entry = {key:string,label:string,branch:boolean?,detail:string?,data:any?}
type Row = {entry:Entry,depth:number,open:boolean,loading:boolean,error:string?}

local function new(options:any)
    local nodes:{[string]:any}={}
    local roots:{any}={}
    local count=0
    local closed=false
    local selected=ui.state(nil::string?)
    local revision=ui.state(0)
    local loader:(Entry)->task.Task<{Entry}> = options.load
    local notify:((Entry)->())?=options.onSelect
    local function changed() revision:set(revision:get()+1) end

    local function register(rows:{Entry},parent:any?,fresh:boolean)
        local depth=if parent then parent.depth+1 else 0
        assert(depth<=128,"tree exceeds depth limit")
        assert((if fresh then 0 else count)+#rows<=8192,"too many cached tree items")
        local seen:{[string]:boolean}={}
        local branch:{any}={}
        for _,item in ipairs(rows) do
            assert(type(item.key)=="string" and item.key:find("%S") and type(item.label)=="string","invalid entry")
            assert(not seen[item.key] and (fresh or not nodes[item.key]),"duplicate tree key")
            seen[item.key]=true
            local record:any={entry=table.freeze(table.clone(item)),depth=depth,parent=parent,open=false}
            table.insert(branch,record)
        end
        return branch
    end
    local function insert(branch:{any})
        for _,record in ipairs(branch) do
            nodes[record.entry.key]=record
            count+=1
        end
    end
    local function flatten():{Row}
        revision:get()
        local rows:{Row}={}
        local function visit(list:{any})
            for _,node in ipairs(list) do
                local row:Row={entry=node.entry,depth=node.depth,open=node.open,loading=node.pending~=nil,error=node.problem}
                table.insert(rows,row)
                table.freeze(row)
                if node.open and node.children then visit(node.children) end
            end
        end
        visit(roots)
        return table.freeze(rows)
    end
    local tree={rows=ui.computed(flatten),selected=selected}
    local function stop(branch:{any})
        for _,node in ipairs(branch) do
            local pending=node.pending
            node.pending=nil
            if pending and pending.handle then node.open=false; task.cancel(pending.handle) end
            if node.children then stop(node.children) end
        end
    end
    function tree:reset(items:{Entry})
        assert(not closed,"tree disposed")
        local nextRoots=register(items,nil,true)
        stop(roots)
        roots=nextRoots
        count=0
        nodes={}
        insert(roots)
        ui.batch(function() selected:set(nil); changed() end)
    end
    function tree:select(key:string)
        local node=assert(nodes[key],"unknown tree key")
        local parent=node.parent
        while parent do
            assert(parent.open,"entry is collapsed")
            parent=parent.parent
        end
        selected:set(key)
        if notify then notify(node.entry) end
    end
    function tree:expand(key:string)
        local node=assert(nodes[key],"unknown tree key")
        assert(node.entry.branch,"not a branch")
        if node.pending then return node.pending.handle end
        node.open=true
        if node.children then
            local prior=node.restoreKey
            node.restoreKey=nil
            changed()
            if prior and selected:get()==key then
                local parent=nodes[prior].parent
                while parent and parent.open do parent=parent.parent end
                if not parent then self:select(prior) end
            end
            return async(function() return true end)
        end
        local ticket:any={}
        node.pending=ticket
        node.problem=nil
        changed()
        ticket.handle=async(function():boolean
            task.onCancel(function()
                if node.pending==ticket then
                    node.pending=nil
                    node.open=false
                    changed()
                end
            end)
            local ok,values=pcall(function()
                return register(await(loader(node.entry)),node,false)
            end)
            if closed or node.pending~=ticket or nodes[key]~=node then return false end
            node.pending=nil
            if ok then
                insert(values)
                node.children=values
            else
                node.problem=tostring(values)
                node.open=false
            end
            changed()
            return ok
        end)
        return ticket.handle
    end
    function tree:collapse(key:string)
        local node=assert(nodes[key],"unknown tree key")
        node.open=false
        stop({node})
        local current=selected:get()
        local parent=if current then nodes[current] else nil
        while parent do
            parent=parent.parent
            if parent==node then
                node.restoreKey=current
                self:select(key)
                break
            end
        end
        changed()
    end
    function tree:dispose()
        if closed then return end
        self:reset({})
        closed=true
    end
    tree:reset(options.roots or {})
    return table.freeze(tree)
end

local function caption(row:Row):string
    local arrow=if row.loading then "…" elseif row.error then "!" elseif not row.entry.branch then "·" elseif row.open then "▾" else "▸"
    return string.rep("  ",math.min(9,row.depth))..arrow.."  "..row.entry.label
end

local function View(o:any):ui.Node
    local m=o.model
    local virtual=ui.rows~=nil and o.virtual~=false
    local capacity=o.pageSize or (if virtual then 512 else 40)
    assert(capacity>=1 and capacity<=(if virtual then 1024 else 128) and capacity%1==0,"invalid tree page size")
    local offset=ui.state(0)
    return ui.Column{gap=6,
        ui.binding(function()
            local rows:{Row}=m.rows:get()
            local start=math.min(offset:get(),math.floor(math.max(0,#rows-1)/capacity)*capacity)
            local finish=math.min(#rows,start+capacity)
            local function activate(row:Row)
                if m.rows:get()~=rows then return end
                local key=row.entry.key
                if row.open then
                    local old=m.selected:get()
                    m:collapse(key)
                    if m.selected:get()==old then m:select(key) end
                else
                    m:select(key)
                    if row.entry.branch then m:expand(key) end
                end
            end
            local function page(content:ui.Node)
                if #rows<=capacity then return content end
                return ui.Column{gap=4,content,
                    ui.Row{gap=6,style={align_items="center"},
                        ui.Button{id=o.id..".previous",text="上一页",disabled=start==0,
                            onClick=function() offset:set(math.max(0,start-capacity)) end},
                        ui.Text{text=string.format("%d / %d",1+start/capacity,math.ceil(#rows/capacity))},
                        ui.Button{id=o.id..".next",text="下一页",disabled=start+capacity>=#rows,
                            onClick=function() offset:set(start+capacity) end},
                    }}
            end
            if virtual and (#rows>32 or o.virtual==true) then
                local data:{ui.RowData}={}
                for i=start+1,finish do
                    local row=rows[i]
                    table.insert(data,{key=row.entry.key,cells={caption(row),row.error or row.entry.detail or ""}})
                end
                return page(ui.VirtualList{id=o.id,source=ui.rows(data),rowHeight=34,
                    style={height=o.height or 320,font_size=13},
                    columns={{title="名称",width=o.labelWidth or 170},{title="详情",width=76}},
                    empty=o.empty or "暂无目录",label=o.label or "目录树",
                    selected=ui.binding(function():number
                        local key=m.selected:get()
                        for i=start+1,finish do if rows[i].entry.key==key then return i-start end end
                        return 0
                    end),
                    onRowClick=function(event)
                        local row=rows[event.index+start]
                        if row and row.entry.key==event.key then activate(row) end
                    end,
                })
            end
            local list:ui.Props={id=o.id,style={height=o.height or 320},gap=2}
            if #rows==0 then
                table.insert(list,ui.Text{text=o.empty or "暂无目录",style={font_size=13,color="$muted"}})
            end
            for i=start+1,finish do
                local row=rows[i]
                local entry=row.entry
                table.insert(list,ui.Button{id=o.id..".row."..i,label=entry.label,
                    style={justify_content="start",align_items="center",flex_direction="row",height=34,padding=6,
                        border_radius=6,gap=6,hover_background="$soft",background=ui.binding(function()
                            return if m.selected:get()==entry.key then "$soft" else "$surface" end)},
                    onClick=function() activate(row) end,
                    ui.Text{text=caption(row),style={font_size=13,color="$text",grow=true}},
                    ui.Text{text=entry.detail or "",style={font_size=12,color="$muted"}},
                })
                if row.error then table.insert(list,ui.Text{text=row.error,style={color="$muted",wrap=true}}) end
            end
            return page(ui.Scroll(list))
        end),
    }
end
return {new=new,View=View}

--!strict
local ui=require("@sdk/ui")
local task=require("@sdk/task")
type Row={key:string,cells:{string}}
type Query={offset:number,limit:number,filter:string,sort:number?,descending:boolean}
type Bookmark={page:number,filter:string,sort:number?,descending:boolean,key:string?}
type Page={total:number,rows:{Row},summary:any?}

local function snapshot(p:Page, spec:Query, width:number)
    assert(p.total>=0 and p.total%1==0 and p.total<=2147483647, "invalid total")
    local count=math.min(spec.limit,math.max(p.total-spec.offset,0))
    assert(#p.rows==count,"page length differs from requested range")
    local seen: {[string]:boolean}={}
    local rows: {Row}={}
    for _,row in ipairs(p.rows) do
        assert(type(row.key)=="string" and row.key:find("%S") and not seen[row.key],"invalid or duplicate row key")
        seen[row.key]=true
        assert(#row.cells==width,"wrong cell count")
        local cells: {string}={}
        for j=1,width do
            assert(type(row.cells[j])=="string","cells must be display strings")
            table.insert(cells,row.cells[j])
        end
        local copy: Row={key=row.key,cells=cells}
        table.insert(rows,copy)
        table.freeze(cells)
        table.freeze(copy)
    end
    local source=if ui.rows then ui.rows(rows) else nil
    return table.freeze({total=p.total,rows=table.freeze(rows),source=source,summary=p.summary,
        page=1+spec.offset/spec.limit,pages=math.max(1,math.ceil(p.total/spec.limit)),spec=table.freeze(table.clone(spec))})
end

local function new(o:any)
    local size=o.pageSize or 64
    local width=#o.columns
    assert(size>=1 and size<=1024 and size%1==0,"pageSize must be between 1 and 1024")
    assert(width>0 and width<=256 and type(o.load)=="function","expected columns and load")
    local initial: Query={offset=0,limit=size,filter="",descending=false}
    local view=ui.state(snapshot({total=0,rows={}},initial,width))
    local pending=ui.state(nil :: any)
    local failure=ui.state(nil :: string?)
    local selection=ui.state(nil :: string?)
    local selected=ui.computed(function()
        local key=selection:get()
        if key then
            for i,row in ipairs(view:get().rows) do if row.key==key then return i end end
        end
        return 0
    end)
    local model={
        view=view,selection=selection,selected=selected,failure=failure,columns=o.columns,
        busy=ui.computed(function() return pending:get()~=nil end),
    }
    local load: (Query)->task.Task<Page> = o.load
    local onSelect: ((Row,number)->())?=o.onSelect
    function model:select(key:string?)
        if not key then selection:set(nil); return end
        local page=view:get()
        for i,row in ipairs(page.rows) do
            if row.key==key then
                selection:set(key)
                local notify=onSelect
                if notify then notify(row,page.spec.offset+i) end
                return
            end
        end
        error("unknown row key")
    end

    function model:cancel()
        local old=pending:get()
        if old and old.handle then task.cancel(old.handle) end
        pending:set(nil)
    end
    local function read(spec:Query):Page
        local request=table.clone(spec)
        table.freeze(request :: any)
        return await(load(request))
    end
    local function fetch(spec:Query, bookmark:Bookmark?)
        model:cancel()
        local job: any={spec=spec}
        local restoredKey=if bookmark then bookmark.key else nil
        pending:set(job)
        failure:set(nil)
        job.handle=async(function()
            task.onCancel(function()
                if pending:get()==job then pending:set(nil) end
            end)
            local ok,page=pcall(function()
                local response=read(spec)
                if spec.offset>0 and spec.offset>=response.total then
                    -- The last page may vanish between queries.
                    spec=table.clone(spec)
                    spec.offset=math.max(0,math.ceil(response.total/size)-1)*size
                    response=read(spec)
                    assert(spec.offset==0 or spec.offset<response.total,"data changed while loading")
                end
                return snapshot(response,spec,width)
            end)
            if pending:get()~=job or task.cancelled() then return false end
            pending:set(nil)
            if not ok then failure:set(tostring(page)); return false end
            local key=if bookmark then restoredKey else selection:get()
            local found=false
            for _,item in ipairs(page.rows) do
                if item.key==key then found=true; break end
            end
            ui.batch(function()
                selection:set(if found then key else nil)
                view:set(page)
            end)
            return true
        end)
        return job.handle
    end
    local function params():Query
        local job=pending:get()
        return table.clone(if job then job.spec else view:get().spec)
    end
    function model:refresh() return fetch(params()) end
    -- Keep history independent of the paged row cache and its native handles.
    function model:bookmark(): Bookmark
        local p=view:get()
        local saved:Bookmark={page=p.page,filter=p.spec.filter,sort=p.spec.sort,
            descending=p.spec.descending,key=selection:get()}
        table.freeze(saved :: any)
        return saved
    end
    function model:restore(saved:Bookmark)
        assert(saved.page>=1 and saved.page%1==0 and (saved.page-1)*size<=2147483647,"invalid page")
        local column=saved.sort
        assert(column==nil or (column>=1 and column<=width and column%1==0),"invalid sort column")
        assert(type(saved.filter)=="string" and type(saved.descending)=="boolean","invalid filter or sort")
        assert(saved.key==nil or type(saved.key)=="string","invalid selection")
        return fetch({offset=(saved.page-1)*size,limit=size,filter=saved.filter,
            sort=column,descending=saved.descending},saved)
    end
    function model:go(page:number)
        assert(page>=1 and page%1==0 and page<=view:get().pages,"invalid page")
        local q=params()
        q.offset=(page-1)*size
        return fetch(q)
    end
    function model:search(text:string)
        local q=params()
        q.offset,q.filter=0,text
        return fetch(q)
    end
    function model:sort(column:number?,descending:boolean?)
        assert(column==nil or (column>=1 and column<=width and column%1==0),"invalid sort column")
        local q=params()
        q.offset,q.sort,q.descending=0,column,descending==true
        return fetch(q)
    end
    function model:reset()
        model:cancel()
        ui.batch(function()
            selection:set(nil)
            failure:set(nil)
            view:set(snapshot({total=0,rows={}},initial,width))
        end)
    end
    return table.freeze(model)
end

-- Old CLI builds do not expose ui.rows. Only the current page crosses into
-- the fallback, which uses the same stable keys and controller as the table.
local function fallback(o:any,m:any,page:any,disabled:ui.Binding<boolean>):ui.Node
    local list: ui.Props={id=o.id,gap=1,style={height=o.height or 340}}
    local function cells(values:{string},strong:boolean): ui.Node
        local line: ui.Props={style={flex_direction="row",gap=4,align_items="center"}}
        for i,text in ipairs(values) do
            table.insert(line,ui.Text{text=text,style={width=m.columns[i].width or 128,
                font_weight=if strong then 600 else 400,font_size=13}})
        end
        return ui.Row(line)
    end
    local titles: {string}={}
    for j=1,#m.columns do table.insert(titles,m.columns[j].title) end
    table.insert(list,cells(titles,true))
    if #page.rows==0 then table.insert(list,ui.Text{text=o.empty or "暂无数据"}) end
    for i=1,#page.rows do
        local row=page.rows[i]
        table.insert(list,ui.Button{id=o.id..".row."..i,label=table.concat(row.cells," "),disabled=disabled,
            style={height=o.rowHeight or 34,padding=6,justify_content="start",hover_background="$soft",
                background=ui.binding(function() return if m.selection:get()==row.key then "$soft" else "$surface" end)},
            onClick=function() if m.view:get()==page then m:select(row.key) end end,cells(row.cells,false)})
    end
    return ui.Scroll(list)
end

local function View(o:any):ui.Node
    local m=o.model
    local function blocked():boolean return m.busy:get() or (o.disabled~=nil and o.disabled:get()) end
    local disabled=ui.binding(blocked)
    assert(type(o.id)=="string" and #o.id>0,"a stable grid id is required")
    return ui.Column{gap=8,
        ui.binding(function()
            local page=m.view:get()
            if not page.source then return fallback(o,m,page,disabled) end
            return ui.Table{id=o.id,label=o.label or "数据表",source=page.source,
                columns=m.columns,selected=m.selected,disabled=disabled,empty=o.empty or "暂无数据",
                rowHeight=o.rowHeight or 34,style={height=o.height or 340},
                onRowClick=function(item)
                    local row=page.rows[item.index]
                    if m.view:get()==page and row and row.key==item.key then m:select(item.key) end
                end}
        end),
        ui.Row{gap=8,style={align_items="center"},
            ui.Text{id=o.id..".page",text=ui.binding(function()
                local p=m.view:get()
                return if m.busy:get() then "加载中…" else string.format("第 %d / %d 页  ·  %d 行",p.page,p.pages,p.total)
            end),style={color="$muted",font_size=13}},
            ui.Spacer(),
            ui.Button{id=o.id..".prev",text="上一页",disabled=ui.binding(function()
                return blocked() or m.view:get().page<=1 end),onClick=function() m:go(m.view:get().page-1) end},
            ui.Button{id=o.id..".next",text="下一页",disabled=ui.binding(function()
                local p=m.view:get()
                return blocked() or p.page>=p.pages end),onClick=function() m:go(m.view:get().page+1) end},
        },
        ui.binding(function()
            local problem=m.failure:get()
            if problem then return ui.Text{id=o.id..".error",text=problem,style={wrap=true}} end
            return ui.Div{style={height=0}}
        end),
    }
end

-- Small in-memory data source. Large inputs should apply filtering and
-- ordering in SQLite, the workbook worker or another asynchronous provider.
local function localPage(rows:{Row},q:Query): Page
    local order: {number}={}
    local keys: {[string]:boolean}={}
    local needle=string.lower(q.filter)
    for i,row in ipairs(rows) do
        assert(not keys[row.key],"duplicate row key")
        keys[row.key]=true
        for _,cell in ipairs(row.cells) do
            if needle=="" or string.find(string.lower(cell),needle,1,true) then table.insert(order,i); break end
        end
    end
    local column=q.sort
    if column then
        table.sort(order,function(a,b)
            local left,right=rows[a].cells[column],rows[b].cells[column]
            if left==right then return a<b end
            if q.descending then return left>right else return left<right end
        end)
    end
    local out: {Row}={}
    for i=q.offset+1,math.min(#order,q.offset+q.limit) do table.insert(out,rows[order[i]]) end
    return {total=#order,rows=out}
end

return {new=new,View=View,localPage=localPage}

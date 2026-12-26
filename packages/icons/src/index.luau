--!strict
local ui=require("@sdk/ui")
type Options = {id:string?,size:number?,label:string?,color:ui.Prop<string>?,weight:number?}

-- A path holds point pairs. A triple is a circle (cx, cy, radius).
local function draw(label: string, props: Options?, paths: {{number}}): ui.Node
    local p: Options = props or {}
    local size=p.size or 20
    assert(size>=8 and size<=512,"expected an icon size between 8 and 512")
    local scale=size/24
    local width=p.weight or math.max(1.25,1.8*scale)
    assert(width>0 and width<=size/2,"invalid icon weight")
    local ink=p.color
    if not ink or (type(ink)=="string" and ink:sub(1,1)=="$") then
        local name=if type(ink)=="string" then ink:sub(2) else "text"
        ink=ui.binding(function(): string
            local value=ui.tokens()[name]
            assert(value and value:sub(1,1)=="#","unknown icon color")
            return value
        end)
    end
    local canvas: ui.Props={id=p.id,label=p.label or label,style={width=size,height=size}}
    for _,path in ipairs(paths) do
        if #path==3 then
            table.insert(canvas,ui.Circle{x=path[1]*scale,y=path[2]*scale,radius=path[3]*scale,
                stroke=ink,stroke_width=width})
        else
            local points: {{number}}={}
            for i=1,#path,2 do table.insert(points,{path[i]*scale,path[i+1]*scale}) end
            table.insert(canvas,ui.Path{points=points,stroke=ink,stroke_width=width,closed=false})
        end
    end
    return ui.Canvas(canvas)
end

-- Keep all geometry inside named exports so the CLI can discard unused paths.
return {
    folder=function(p: Options?) return draw("文件夹",p,{{2,6,3,5,9,5,12,8,21,8,22,9,22,18,21,19,3,19,2,18,2,6},{2,10,22,10}}) end,
    folderOpen=function(p: Options?) return draw("打开文件夹",p,{{2,17,2,5,9,5,12,8,20,8,20,10},{2,19,5,11,22,11,19,19,2,19}}) end,
    file=function(p: Options?) return draw("文件",p,{{5,2,14,2,19,7,19,22,5,22,5,2},{14,2,14,7,19,7},{8,12,16,12},{8,16,14,16}}) end,
    search=function(p: Options?) return draw("搜索",p,{{10,10,7},{15,15,22,22}}) end,
    filter=function(p: Options?) return draw("筛选",p,{{2,4,22,4,14,13,14,19,10,21,10,13,2,4}}) end,
    grid=function(p: Options?) return draw("表格",p,{{3,4,21,4,21,20,3,20,3,4},{3,9,21,9},{3,15,21,15},{10,9,10,20}}) end,
    upload=function(p: Options?) return draw("上传",p,{{12,16,12,3},{6,9,12,3,18,9},{3,15,3,21,21,21,21,15}}) end,
    download=function(p: Options?) return draw("下载",p,{{12,3,12,16},{6,10,12,16,18,10},{3,15,3,21,21,21,21,15}}) end,
    importFile=function(p: Options?) return draw("导入",p,{{10,3,19,3,19,21,10,21},{2,12,14,12},{9,7,14,12,9,17}}) end,
    exportFile=function(p: Options?) return draw("导出",p,{{14,3,5,3,5,21,14,21},{10,12,22,12},{17,7,22,12,17,17}}) end,
    save=function(p: Options?) return draw("保存",p,{{3,3,17,3,21,7,21,21,3,21,3,3},{7,3,7,9,16,9,16,3},{7,21,7,14,17,14,17,21}}) end,
    trash=function(p: Options?) return draw("移到回收站",p,{{3,6,21,6},{9,6,9,3,15,3,15,6},{5,6,6,21,18,21,19,6},{10,10,10,17},{14,10,14,17}}) end,
    disk=function(p: Options?) return draw("磁盘",p,{{2,14,6,4,18,4,22,14,22,20,2,20,2,14,22,14},{5,17,7,17},{9,17,11,17}}) end,
    home=function(p: Options?) return draw("主页",p,{{2,11,12,3,22,11},{5,9,5,21,10,21,10,15,14,15,14,21,19,21,19,9}}) end,
    chart=function(p: Options?) return draw("图表",p,{{3,3,3,21,22,21},{8,18,8,13},{13,18,13,5},{18,18,18,9}}) end,
    settings=function(p: Options?) return draw("设置",p,{{3,6,8,6},{10,6,2},{12,6,21,6},{3,12,14,12},{16,12,2},{18,12,21,12},{3,18,5,18},{7,18,2},{9,18,21,18}}) end,
    plus=function(p: Options?) return draw("新增",p,{{4,12,20,12},{12,4,12,20}}) end,
    minus=function(p: Options?) return draw("减少",p,{{4,12,20,12}}) end,
    close=function(p: Options?) return draw("关闭",p,{{5,5,19,19},{5,19,19,5}}) end,
    check=function(p: Options?) return draw("完成",p,{{3,12,9,18,21,5}}) end,
    left=function(p: Options?) return draw("上一项",p,{{15,4,7,12,15,20}}) end,
    right=function(p: Options?) return draw("下一项",p,{{9,4,17,12,9,20}}) end,
    up=function(p: Options?) return draw("向上",p,{{4,15,12,7,20,15}}) end,
    down=function(p: Options?) return draw("向下",p,{{4,9,12,17,20,9}}) end,
    copy=function(p: Options?) return draw("复制",p,{{8,8,21,8,21,21,8,21,8,8},{5,16,3,16,3,3,16,3,16,5}}) end,
    refresh=function(p: Options?) return draw("刷新",p,{{21,10,19,6,15,3,10,3,5,6,3,11},{21,4,21,10,15,10},{3,14,5,18,9,21,14,21,19,18,21,13},{3,20,3,14,9,14}}) end,
    edit=function(p: Options?) return draw("编辑",p,{{3,21,4,16,17,3,21,7,8,20,3,21},{14,6,18,10}}) end,
    clock=function(p: Options?) return draw("时间",p,{{12,12,9},{12,6,12,12,16,15}}) end,
    info=function(p: Options?) return draw("信息",p,{{12,12,9},{12,10,12,17},{12,6,12,8}}) end,
    warning=function(p: Options?) return draw("警告",p,{{12,3,22,21,2,21,12,3},{12,9,12,14},{12,16,12,18}}) end,
    archive=function(p: Options?) return draw("归档",p,{{3,3,21,3,21,8,3,8,3,3},{5,8,5,21,19,21,19,8},{9,12,15,12}}) end,
    list=function(p: Options?) return draw("列表",p,{{2,6,5,6},{8,6,22,6},{2,12,5,12},{8,12,22,12},{2,18,5,18},{8,18,22,18}}) end,
    sun=function(p: Options?) return draw("浅色",p,{{12,12,5},{12,1,12,5},{12,19,12,23},{1,12,5,12},{19,12,23,12},{4,4,7,7},{17,17,20,20},{4,20,7,17},{17,7,20,4}}) end,
    moon=function(p: Options?) return draw("深色",p,{{10,3,6,5,3,10,4,15,7,19,12,21,17,20,21,15,16,16,12,14,9,10,9,6,10,3}}) end,
    undo=function(p: Options?) return draw("撤销",p,{{9,5,3,11,9,17},{3,11,15,11,19,13,21,16,21,20}}) end,
    redo=function(p: Options?) return draw("重做",p,{{15,5,21,11,15,17},{21,11,9,11,5,13,3,16,3,20}}) end,
    play=function(p: Options?) return draw("开始",p,{{6,3,21,12,6,21,6,3}}) end,
    stop=function(p: Options?) return draw("停止",p,{{5,5,19,5,19,19,5,19,5,5}}) end,
    menu=function(p: Options?) return draw("菜单",p,{{3,6,21,6},{3,12,21,12},{3,18,21,18}}) end,
    sort=function(p: Options?) return draw("排序",p,{{7,21,7,3},{2,8,7,3,12,8},{17,3,17,21},{12,16,17,21,22,16}}) end,
}

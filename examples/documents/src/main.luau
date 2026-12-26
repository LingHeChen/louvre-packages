--!strict
local ui, dialog = require("ui"), require("dialog")
local kit,icons,forms = require("kit"),require("icons"),require("forms")
local docx,pptx = require("docx"),require("pptx")

ui.theme{mode="light",background="#F2F0EB",surface="#FFFDF9",text="#2B2B32",muted="#67646A",
    accent="#763E54",hover="#643448",pressed="#512A38",soft="#F4E5DD",border="#E6DCD3",focus="#995B4B"}
local file = ui.state("")
local loaded = ui.state("")
local status = ui.state("原文件将保持不变")
local busy = ui.state(false)
local notes = ui.state(false)
local page = ui.state({offset=0,total=0,lines={} :: {string}})
local caption = ui.state("内容预览")
local form = forms.new({find="",text="",output=""},{find=forms.required("请输入要查找的文字")})
local step=8
local function read(path:string,offset:number)
    local lines:{string}={}
    local total:number
    local title:string
    local limits:docx.Window={offset=offset, limit=step}
    if string.lower(path):sub(-5)==".docx" then
        local data=await(docx.read(path,limits))
        total=data.total
        title=string.format("Word   ·   %d 段   ·   %d 张表",total,data.tables)
        for _,p in ipairs(data.paragraphs) do
            table.insert(lines,string.format("%02d   %s%s",p.index,if p.inTable then "表格  " else "",p.text))
        end
    else
        assert(string.lower(path):sub(-5)==".pptx","请选择 .docx 或 .pptx")
        local deck=await(pptx.read(path,limits))
        total=deck.total
        title=string.format("PowerPoint   ·   %d 页",total)
        for _,slide in ipairs(deck.slides) do
            local footer=if #slide.notes>0 then "\n备注   "..table.concat(slide.notes,"  ") else ""
            table.insert(lines,string.format("%02d   %s%s",slide.index,if slide.hidden then "隐藏  " else "",
                table.concat(slide.paragraphs,"  "))..footer)
        end
    end
    ui.batch(function()
        loaded:set(path)
        page:set({lines=lines,offset=offset,total=total})
        caption:set(title)
    end)
end
local function run(message:string,fn:()->string)
    if busy:get() then return end
    busy:set(true)
    status:set(message)
    async(function()
        local ok, result=pcall(fn)
        status:set(if ok then result else "操作失败 · "..tostring(result))
        busy:set(false)
    end)
end
local function open()
    run("正在读取",function()
        local path=file:get()
        if path=="" then path=await(dialog.open({label="选择文档"})) or "" end
        if path=="" then return "已取消" end
        file:set(path)
        read(path,0)
        form:reset()
        notes:set(false)
        return "已读取文档"
    end)
end
local function travel(by:number)
    run("正在翻页",function()
        read(loaded:get(),page:get().offset+by)
        return "已读取文档"
    end)
end
local function write()
    if not form:validate() then status:set(form:error("find") or "查找内容为空"); return end
    run("正在生成副本",function()
        local fields=form:values()
        local path:string=loaded:get()
        local name:string=fields.output
        if name=="" then name=await(dialog.save({name=string.format("修订副本%s",string.sub(path,-5))})) or "" end
        if name=="" then return "已取消" end
        local result
        if string.lower(path):sub(-5)==".docx" then
            result=await(docx.replace(path,name,{find=fields.find,text=fields.text}))
        else
            result=await(pptx.replace(path,name,{find=fields.find,text=fields.text,includeNotes=notes:get()}))
        end
        return string.format("副本已保存 · 替换 %d 处",result.matches)
    end)
end
local function preview():ui.Node
    local p=page:get()
    if #p.lines==0 then
        return kit.Empty{title=if loaded:get()=="" then "打开一份文档" else "没有正文",
            icon=icons.file{size=32,color="$accent"},description="支持 Word 正文和表格、PowerPoint 页面和演讲者备注"}
    end
    local group:ui.Props={gap=12,style={height=332,overflow="scroll"}}
    for i,line in ipairs(p.lines) do
        table.insert(group,ui.Text{id="line."..i,text=line,style={wrap=true,font_size=14}})
    end
    return ui.Column(group)
end
return ui.app{title="文档校对台",width=942,height=640,
    root=ui.Column{gap=18,style={padding=24,grow=true,background="$background"},
        kit.Toolbar{title="文档校对台",
            ui.Input{id="file",label="源文件",model=file,style={width=390},placeholder="选择文档或输入路径",onSubmit=open},
            kit.Button{id="pick",text="选取",variant="secondary",disabled=busy,onClick=function()
                file:set("")
                open()
            end},
            kit.Button{id="open",text="读取",disabled=busy,onClick=open},
        },
        ui.Row{gap=16,style={grow=true},
            ui.Column{gap=14,style={width=523,padding=18,grow=true,background="$surface",border_radius=12},
                ui.Text{id="caption",text=caption,style={font_weight=600,font_size=17}},
                ui.Divider(),
                ui.binding(preview),
                ui.Spacer(),
                ui.Row{gap=10,style={align_items="center"},
                    ui.Text{text=ui.binding(function()
                        local p=page:get()
                        return if p.total==0 then "" else string.format("%d – %d  /  %d",p.offset+1,p.offset+#p.lines,p.total)
                    end),style={font_size=13,color="$muted"}},
                    ui.Spacer(),
                    kit.Button{id="prev",text="上一页",variant="secondary",disabled=ui.binding(function()
                        return busy:get() or page:get().offset==0 end),onClick=function() travel(-step) end},
                    kit.Button{id="next",text="下一页",variant="secondary",disabled=ui.binding(function()
                        local p=page:get()
                        return busy:get() or p.offset+step>=p.total end),onClick=function() travel(step) end},
                },
            },
            ui.Column{gap=14,style={width=334,background="$surface",border_radius=12,padding=18},
                ui.Text{text="全文替换",style={font_weight=600,font_size=17}},
                ui.Text{text="匹配区分大小写，结果将写入新文件。",style={color="$muted",font_size=13}},
                ui.Input{id="find",label="查找",placeholder="查找文字",model=form:field("find")},
                ui.Input{id="replacement",label="替换",placeholder="替换为，留空表示删除",model=form:field("text")},
                ui.Checkbox{id="notes",text="包括演讲者备注",model=notes,disabled=ui.binding(function()
                    return string.lower(loaded:get()):sub(-5)~=".pptx" end)},
                ui.Input{id="output",label="保存副本",placeholder="选择新路径或输入绝对路径",model=form:field("output")},
                kit.Button{id="save",text="替换并另存",onClick=write,disabled=ui.binding(function()
                    return loaded:get()=="" or loaded:get()~=file:get() or busy:get()
                end)},
                ui.Text{id="status",text=status,style={wrap=true,font_size=13,color="$muted"}},
            },
        },
    },
}

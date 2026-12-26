--!strict
local ui,dialog,shell = require("ui"),require("dialog"),require("shell")
local kit,icons = require("kit"),require("icons")
local jobs = require("jobs")
local grid,treeview = require("datagrid"),require("treeview")
local files,zip = require("filekit"),require("archive")
local browser = require("./browser").new()
ui.theme{mode="light",background="#F1F3F7",surface="#FFFFFF",text="#1A2840",muted="#5F6C80",
    accent="#3855AA",hover="#31478D",pressed="#253A74",soft="#E5ECFC",border="#DBE1EB",focus="#A35C36"}

local path,archive=ui.state(""),ui.state("")
local message=ui.state("先选择要分析的文件夹。扫描不会修改文件。")
local queue=jobs.new({concurrency=1})
local current=ui.state(nil :: jobs.Job<string>?)
local function busy():boolean return current:get()~=nil end
local function submit(label:string,fn:(jobs.Report,number)->string)
    if busy() then return end
    local job=queue:submit(label,fn)
    current:set(job)
    async(function()
        local result=await(job:wait())
        if current:get()==job then
            message:set(if result.status=="cancelled" then "操作已取消" elseif result.status=="error"
                then "未完成 · "..(result.error or "") else (result.data or "已完成"))
            current:set(nil)
        end
    end)
end
local function scan()
    submit("正在扫描",function(report)
        local root=path:get()
        if root=="" then root=await(dialog.directory({label="选择分析目录"})) or "" end
        if root=="" then return "已取消" end
        path:set(root)
        local result=await(files.scan(root,nil,report))
        browser.install(result)
        return string.format("%s · 跳过 %d 项及 %d 个链接",if result.truncated then "已到扫描上限" else "扫描完成",
            result.skipped,result.links)
    end)
end
local function locate()
    submit("正在定位",function()
        local entry=assert(browser.selected())
        assert(await(shell.reveal(entry.path)),"请通过选取目录授权")
        return "已在文件管理器中显示"
    end)
end
local function create()
    submit("正在打包",function(report)
        local entry=assert(browser.selected())
        local out=archive:get()
        if out=="" then out=await(dialog.save({name=entry.name..".zip"})) or "" end
        if out=="" then return "已取消" end
        local result=await(zip.create(out,{{path=entry.path}},report))
        archive:set(out)
        return string.format("已创建 ZIP · %d 个文件",result.count)
    end)
end
local function preview()
    submit("正在预览",function(report)
        local selected=archive:get()
        if selected=="" then selected=await(dialog.open({label="选择 ZIP 文件"})) or "" end
        if selected=="" then return "已取消" end
        local page=await(zip.list(selected,{limit=3},report))
        archive:set(selected)
        local names:{string}={}
        for _,entry in ipairs(page.entries) do table.insert(names,entry.name) end
        return string.format("共 %d 项 · %s · %s",page.total,files.size(page.bytes),table.concat(names,"、"))
    end)
end
local function extract()
    submit("正在解压",function(report)
        local file:string=archive:get()
        local dest=string.format("%s - 已解压",string.sub(file,1,-5))
        local result=await(zip.extract(file,dest,nil,report))
        return string.format("已解压 %d 个文件至同名新目录",result.count)
    end)
end
local function metrics()
    local s=browser.scan:get()
    if not s then return "尚未扫描" end
    return string.format("%s    %d 个文件    %d 个目录",files.size(s.root.bytes),s.files,s.directories)
end
local function search()
    if browser.scan:get() then browser.list:search(browser.keyword:get()) end
end
return ui.app{title="文件透视",width=1036,height=784,
    root=ui.component{key="files",onUnmount=function() queue:dispose(); browser.dispose() end,
        render=function()
            return ui.Column{gap=14,style={padding=22,background="$background",grow=true},
                kit.Toolbar{title="文件透视",
                    ui.Input{id="path",label="分析目录",placeholder="选择文件夹或输入绝对路径",model=path,style={width=400},onSubmit=scan},
                    kit.Button{id="choose",text="选取",variant="secondary",disabled=ui.binding(busy),onClick=function()
                        if not busy() then path:set(""); scan() end
                    end},
                    kit.Button{id="scan",text="扫描",disabled=ui.binding(busy),onClick=scan},
                    kit.Button{id="cancel",text="取消",variant="secondary",disabled=ui.binding(function() return not busy() end),
                        onClick=function() local job=current:get(); if job then job:cancel() end end},
                },
                ui.Row{gap=12,style={align_items="center"},
                    icons.disk{size=23,color="$accent"},
                    ui.Text{id="metrics",text=ui.binding(metrics),style={font_size=17,font_weight=600}},
                    ui.Spacer(),
                    ui.binding(browser.plot),
                    ui.Text{text="按文件长度统计",style={color="$muted",font_size=13}},
                },
                ui.Row{gap=14,style={grow=true},
                    ui.Column{gap=10,style={width=302,background="$surface",border_radius=12,padding=14},
                        ui.Row{gap=8,style={align_items="center"},icons.folder{color="$accent"},
                            ui.Text{text="文件夹",style={font_weight=600}}},
                        ui.Divider(),
                        treeview.View{id="tree",model=browser.tree,height=362,empty="扫描后展开目录"},
                    },
                    ui.Column{gap=9,style={background="$surface",border_radius=12,padding=14,grow=true},
                        ui.Row{gap=8,style={align_items="center"},
                            ui.Text{id="heading",text=browser.title,style={font_weight=600,grow=true}},
                            ui.Input{id="search",label="搜索文件",model=browser.keyword,placeholder="按名称查找",style={width=164},onSubmit=search},
                            kit.Button{id="go",text="查找",variant="secondary",onClick=search},
                            kit.Button{id="largest",text=ui.binding(function()
                                return if browser.largest:get() then "当前目录" else "最大文件" end),
                                disabled=ui.binding(function() return not browser.scan:get() end),onClick=browser.toggle},
                        },
                        grid.View{id="entries",label="磁盘文件",model=browser.list,height=260,rowHeight=32,empty="暂无条目"},
                        ui.Row{gap=8,style={align_items="center"},
                            ui.Text{id="selected",text=ui.binding(function():string
                                local entry=browser.selected()
                                return if entry then entry.name else "选择一个文件可打包"
                            end),style={grow=true,color="$muted",font_size=13}},
                            kit.Button{id="locate",text="定位",variant="secondary",onClick=locate,
                                disabled=ui.binding(function() return busy() or not browser.selected() end)},
                            kit.Button{id="create",text="打包所选",onClick=create,disabled=ui.binding(function():boolean
                                local entry=browser.selected()
                                return busy() or not entry or entry.directory
                            end)},
                        },
                    },
                },
                kit.Toolbar{title="ZIP 归档",
                    ui.Input{id="archive",model=archive,label="压缩包路径",placeholder="新建时输入路径，或选择已有 ZIP 预览",
                        style={width=380}},
                    kit.Button{id="preview",text="预览",variant="secondary",disabled=ui.binding(busy),onClick=preview},
                    kit.Button{id="extract",text="解压到新目录",disabled=ui.binding(function()
                        return busy() or archive:get()=="" end),onClick=extract},
                },
                ui.Text{id="status",text=ui.binding(function()
                    local job=current:get()
                    if job then
                        local state=job.state:get()
                        return string.format("%s   %d%%", state.label,state.progress)
                    end
                    return message:get()
                end),style={font_size=13,color="$muted",wrap=true}},
            }
        end,
    },
}

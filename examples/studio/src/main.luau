--!strict
local ui,store=require("ui"),require("store")
local kit,icons,forms,query=require("kit"),require("icons"),require("forms"),require("query")

local function theme(dark:boolean)
    if dark then
        ui.theme{mode="dark",background="#162521",surface="#20342F",text="#F2F4E7",muted="#AEC1B7",
            accent="#166B58",hover="#1C806A",pressed="#115647",soft="#304841",border="#435A50",focus="#E2B984"}
    else
        ui.theme{mode="light",background="#F0F1EA",surface="#FFFDF8",text="#162E2A",muted="#536C64",
            accent="#1D5E50",hover="#17493F",pressed="#103D35",soft="#E3EFE8",border="#DCE3DB",focus="#BE783D"}
    end
end
theme(false)

local defaults={title="一趟慢车",by="林风",dark=false,
    body="清晨六点，站台上的小卖部刚刚卷起铁门。\n\n火车沿着山脚缓缓向北，窗边的茶水轻轻晃动。"}
local page=ui.state("write","page")
local draft=ui.state(nil :: forms.Form?)
local read=query.new(function(key:string,_attempt:number)
    return store.get(key,defaults)
end)
local function load()
    async(function()
        local snapshot=await(read:fetch("draft"))
        if snapshot.status=="success" then
            local values=snapshot.data
            local form=forms.new(values,{title=forms.required("请填写标题"),by=forms.required("请填写署名")})
            theme(values.dark)
            draft:set(form)
        end
    end)
end

local function editor(f:forms.Form): ui.Node
    local function save()
        f:submit(function(values)
            assert(await(store.set("draft",values)),"未能保存草稿")
            read:invalidate("draft")
        end)
    end
    local function reset()
        f:reset()
        theme(f:values().dark)
    end
    local writing=kit.Section{title="正文",
        ui.Input{id="title",label="标题",model=f:field("title"),placeholder="文章标题",
            style={font_size=18,font_weight=600,height=46}},
        ui.TextArea{id="body",label="正文",model=f:field("body"),style={height=255,font_size=16,padding=16}},
        ui.Row{style={align_items="center"},
            ui.Text{id="length",text=ui.binding(function()
                return tostring(utf8.len(f:values().body) or 0).." 字符"
            end),style={color="$muted",font_size=13}},
            ui.Spacer(),ui.Text{text=ui.binding(function() return f:values().by end),style={color="$muted"}},
        },
    }
    local settings=kit.Section{title="写作偏好",
        kit.Setting{title="署名",description="和正文保存在一起",control=ui.Input{id="by",label="署名",
            model=f:field("by"),style={width=200}}},
        ui.Divider(),
        kit.Setting{title="深色主题",description="即时切换工作台配色",
            control=ui.Toggle{id="dark",label="深色主题",model=f:field("dark"),onChange=theme}},
    }
    return ui.Row{gap=18,style={grow=true},
        kit.Sidebar{id="nav",selected=page,width=188,title="白页",
            items={{key="write",text="写作"},{key="settings",text="偏好设置"}},
            footer=ui.Row{gap=6,style={align_items="center"},icons.disk{color="$muted",size=16},
                ui.Text{"保存在本机",style={font_size=12,color="$muted"}}}},
        ui.Column{gap=14,style={grow=true},
            kit.Toolbar{title="我的草稿",
                kit.Button{id="reset",text="还原",variant="secondary",icon=icons.undo{size=17},
                    onClick=reset,disabled=f.submitting},
                kit.Button{id="save",text="保存",shortcut="mod+s",icon=icons.save{color="$onAccent",size=17},
                    onClick=save,disabled=f.submitting}},
            ui.binding(function() return if page:get()=="settings" then settings else writing end),
            ui.binding(function()
                local problem=f:error("title") or f:error("by") or f.failure:get()
                if problem then return kit.Notice{id="error",text=problem,tone="error",icon=icons.warning()} end
                return ui.Text{id="status",text=if f.submitting:get() then "正在保存…"
                    elseif f.dirty:get() then "有未保存的修改" else "已同步到本机",style={color="$muted"}}
            end),
        },
    }
end

local main=ui.component{
    key="studio",
    onMount=load,
    onUnmount=function() read:dispose() end,
    render=function()
        local f=draft:get()
        if f then return editor(f) end
        if read.result:get().status=="error" then
            return kit.Empty{title="读取草稿失败",description=read.result:get().error,
                action=kit.Button{id="retry",text="重试",onClick=load}}
        end
        return kit.Loading{text="正在读取草稿…"}
    end,
}
return ui.app{title="白页写作台",width=930,height=610,
    root=ui.Column{style={padding=20,grow=true,background="$background"},main}}

--!strict
-- Components consume the host's live theme. No global theme or icon dependency.
local ui = require("@sdk/ui")
local Kit = {}

local function title(value: ui.Prop<string>, size: number): ui.Node
    return ui.Text{text=value, style={font_size=size, font_weight=600, color="$text"}}
end

local function caption(value: ui.Prop<string>): ui.Node
    return ui.Text{text=value, style={font_size=13, color="$muted", wrap=true}}
end

local function content(props: any): ui.Props
    local row: ui.Props = {id=props.id, gap=props.gap or 10}
    for _, item in ipairs(props) do table.insert(row, item) end
    return row
end

local function card(): ui.Style
    return {padding=16, border_color="$border", border_width=1,
        border_radius=12, background="$surface"}
end

function Kit.Button(p: any): ui.Node
    local variant = p.variant or "primary"
    assert(variant=="primary" or variant=="secondary" or variant=="quiet", "invalid button variant")
    assert(p.text or (p.icon and p.label), "icon button requires a label")
    local primary = variant=="primary"
    local style: ui.Style = {
        padding=9, border_radius=8, font_size=14, font_weight=600, focus_color="$focus",
        gap=7, flex_direction="row", align_items="center", justify_content="center",
        color=if primary then "$onAccent" else "$text", width=p.width,
    }
    if not primary then
        style.background, style.hover_background, style.active_background = "$surface", "$soft", "$border"
        if variant=="secondary" then style.border_color,style.border_width="$border",1 end
    end
    local props: ui.Props = {id=p.id, label=p.label or p.text, onClick=p.onClick, shortcut=p.shortcut,
        disabled=p.disabled, autofocus=p.autofocus, style=style}
    if p.icon then
        table.insert(props, p.icon)
        if p.text then
            table.insert(props, ui.Text{text=p.text, style={color=style.color, font_weight=600}})
        end
    else
        props.text=p.text
    end
    return ui.Button(props)
end

function Kit.Toolbar(p: any): ui.Node
    local row=content(p)
    row.style={align_items="center",padding=12,background="$surface",border_radius=10}
    if p.title then
        table.insert(row, 1, title(p.title,17))
        table.insert(row, 2, ui.Spacer())
    end
    return ui.Row(row)
end

function Kit.Sidebar(p: any): ui.Node
    assert(p.id and p.selected and #p.items>0, "sidebar needs id, selected state and items")
    local pane: ui.Props = {id=p.id,gap=6,
        style={width=p.width or 208,padding=14,background="$surface",border_radius=12}}
    if p.title then table.insert(pane,title(p.title,17)) end
    local onChange: ((string)->())? = p.onChange
    local items: {{key:string,text:ui.Prop<string>,disabled:ui.Prop<boolean>?,icon:ui.Node?}}=p.items
    for _,item in ipairs(items) do
        local key=item.key
        assert(type(key)=="string" and key~="", "invalid sidebar item key")
        local active=ui.binding(function() return p.selected:get()==key end)
        local tab: ui.Props = {
            id=p.id.."."..key, label=item.text, checked=active, disabled=item.disabled,
            onClick=function()
                if p.selected:get()==key then return end
                p.selected:set(key)
                if onChange then onChange(key) end
            end,
            style={align_items="center",flex_direction="row",gap=9,focus_color="$focus"},
        }
        if item.icon then
            table.insert(tab,item.icon)
            table.insert(tab,ui.Text{text=item.text,style={font_weight=600,color=ui.binding(function()
                return if p.selected:get()==key then "$onAccent" else "$text"
            end)}})
        else
            tab.text=item.text
        end
        table.insert(pane,ui.Tab(tab))
    end
    if p.footer then
        table.insert(pane,ui.Spacer())
        table.insert(pane,p.footer)
    end
    return ui.Column(pane)
end

function Kit.Section(p: any): ui.Node
    local pane=content(p)
    pane.style=card()
    if p.description then table.insert(pane,1,caption(p.description)) end
    if p.title then table.insert(pane,1,title(p.title,16)) end
    return ui.Column(pane)
end

function Kit.Setting(p: any): ui.Node
    local copy: ui.Props={gap=4,style={grow=true},title(p.title,14)}
    if p.description then table.insert(copy,caption(p.description)) end
    return ui.Row{id=p.id,gap=14,style={align_items="center"},ui.Column(copy),assert(p.control)}
end

function Kit.Empty(p: any): ui.Node
    local pane: ui.Props={id=p.id,gap=10,style={align_items="center",padding=28}}
    if p.icon then table.insert(pane,p.icon) end
    table.insert(pane,title(p.title,16))
    if p.description then table.insert(pane,caption(p.description)) end
    if p.action then table.insert(pane,p.action) end
    return ui.Column(pane)
end

function Kit.Notice(p: any): ui.Node
    local tone=p.tone or "info"
    assert(tone=="info" or tone=="error" or tone=="success","invalid notice tone")
    local color=ui.binding(function()
        local dark=ui.tokens().mode=="dark"
        if tone=="error" then return if dark then "#FFACA3" else "#A52A26" end
        if tone=="success" then return if dark then "#83DEBB" else "#126245" end
        return "$text"
    end)
    local row: ui.Props={id=p.id,gap=10,style={background="$soft",padding=12,border_radius=8,align_items="center"}}
    if p.icon then table.insert(row,p.icon) end
    table.insert(row,ui.Text{text=p.text,style={grow=true,wrap=true,color=color}})
    if p.action then table.insert(row,p.action) end
    return ui.Row(row)
end

function Kit.Loading(p: any): ui.Node
    local pane: ui.Props={id=p.id,gap=6,caption(p.text or "加载中…")}
    if p.progress then
        table.insert(pane,ui.Progress{min=0,max=100,value=p.progress})
    else
        pane.animate={property="opacity",from=0.55,to=1,duration_ms=900,repeat_forever=true}
    end
    return ui.Column(pane)
end

return Kit

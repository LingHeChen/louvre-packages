--!strict
local ui = require("@sdk/ui")
type Options = {id:string?,label:string,values:{number},width:number?,height:number?,
    color:string?,negativeColor:string?,baseline:boolean?,empty:string?}

local function ink(color:string):ui.Prop<string>
    if color:sub(1,1) ~= "$" then return color end
    local name=color:sub(2)
    return ui.binding(function():string
        return assert(ui.tokens()[name],"unknown chart color")
    end)
end

local function draw(kind:string,o:Options):ui.Node
    local small = kind=="spark"
    local bars = kind=="bar"
    local w,h=o.width or (if small then 116 else 320),o.height or (if small then 32 else 140)
    local count=#o.values
    assert(w>=12 and w<=8192 and h>=12 and h<=8192,"invalid chart bounds")
    assert(o.label:find("%S"),"chart needs a descriptive label")
    if count==0 then
        return ui.Text{id=o.id,label=o.label,text=o.empty or "暂无数据",style={width=w,height=h,color="$muted"}}
    end
    assert(count <= (if bars then 128 else 256),"aggregate values before plotting")
    local lo,hi=math.huge,-math.huge
    for _,v in ipairs(o.values) do
        assert(math.abs(v)<math.huge,"expected finite values")
        lo,hi=math.min(lo,v),math.max(hi,v)
    end
    if bars or o.baseline then lo,hi=math.min(0,lo),math.max(0,hi) end
    -- Normalize before subtraction to avoid overflow with large mixed signs.
    local scale=math.max(math.abs(lo),math.abs(hi))
    if scale==0 then scale=1 end
    lo,hi=lo/scale,hi/scale
    local pad=3
    local function y(n:number):number
        if lo==hi then return h/2 end
        return pad+((hi-n/scale)/(hi-lo))*(h-2*pad)
    end
    local canvas:ui.Props={id=o.id,label=o.label,style={width=w,height=h}}
    local color=ink(o.color or "$accent")
    local negative=ink(o.negativeColor or "#C95844")
    if bars or o.baseline then
        local zero=y(0)
        table.insert(canvas,ui.Path{points={{0,zero},{w,zero}},stroke=ink("$border"),stroke_width=1,closed=false})
    end
    if bars then
        local pitch=(w-2*pad)/count
        local zero=y(0)
        for i,v in ipairs(o.values) do
            if v~=0 then
                local top=y(v)
                table.insert(canvas,ui.Rect{x=pad+(i-0.86)*pitch,y=math.min(top,zero),
                    width=pitch*0.72,height=math.abs(top-zero),fill=if v<0 then negative else color})
            end
        end
    elseif count==1 then
        table.insert(canvas,ui.Circle{x=w/2,y=y(o.values[1]),radius=2.5,fill=color})
    else
        local points:{{number}}={}
        for i,v in ipairs(o.values) do table.insert(points,{pad+(i-1)*(w-2*pad)/(count-1),y(v)}) end
        table.insert(canvas,ui.Path{points=points,stroke=color,stroke_width=2,closed=false})
        if not small and count<=16 then
            for _,p in ipairs(points) do table.insert(canvas,ui.Circle{x=p[1],y=p[2],radius=2.5,fill=color}) end
        end
    end
    return ui.Canvas(canvas)
end
return {
    Bar=function(o:Options) return draw("bar",o) end,
    Line=function(o:Options) return draw("line",o) end,
    Sparkline=function(o:Options) return draw("spark",o) end,
}

--!strict
local ui=require("@sdk/ui")
local task=require("@sdk/task")
export type Entry = {key:string,label:string,branch:boolean?,detail:string?,data:any?}
export type Row = {entry:Entry,depth:number,open:boolean,loading:boolean,error:string?}
export type Tree = {
    rows:ui.Computed<{Row}>,selected:ui.State<string?>,
    select:(Tree,string)->(),expand:(Tree,string)->task.Task<boolean>,
    collapse:(Tree,string)->(),reset:(Tree,{Entry})->(),dispose:(Tree)->(),
}
export type Options = {roots:{Entry}?,load:(Entry)->task.Task<{Entry}>,onSelect:((Entry)->())?}
return (nil::any) :: {
    new:(Options)->Tree,
    View:({id:string,model:Tree,height:number?,pageSize:number?,empty:string?,virtual:boolean?,label:string?,labelWidth:number?})->ui.Node,
}

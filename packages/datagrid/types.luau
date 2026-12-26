--!strict
local ui=require("@sdk/ui")
local task=require("@sdk/task")
export type Row={key:string,cells:{string}}
export type Query={offset:number,limit:number,filter:string,sort:number?,descending:boolean}
export type Bookmark={read page:number,read filter:string,read sort:number?,read descending:boolean,read key:string?}
export type Page={total:number,rows:{Row},summary:any?}
export type Column={title:string,width:number?,tabular:boolean?}
export type ViewState=Page & {page:number,pages:number,spec:Query}
type Read<T> = {get:(Read<T>)->T}
export type Grid={
    view:Read<ViewState>,selected:Read<number>,selection:Read<string?>,
    busy:ui.Computed<boolean>,failure:Read<string?>,columns:{Column},
    refresh:(Grid)->task.Task<boolean>,go:(Grid,number)->task.Task<boolean>,
    bookmark:(Grid)->Bookmark,restore:(Grid,Bookmark)->task.Task<boolean>,
    sort:(Grid,number?,boolean?)->task.Task<boolean>,search:(Grid,string)->task.Task<boolean>,
    select:(Grid,string?)->(),cancel:(Grid)->(),reset:(Grid)->(),
}
type Options={columns:{Column},pageSize:number?,load:(Query)->task.Task<Page>,onSelect:((Row,number)->())?}
return (nil::any) :: {
    new:(Options)->Grid,localPage:({Row},Query)->Page,
    View:({id:string,model:Grid,label:string?,height:number?,rowHeight:number?,empty:string?,disabled:Read<boolean>?})->ui.Node,
}

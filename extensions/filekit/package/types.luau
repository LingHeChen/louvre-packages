--!strict
local task=require("@sdk/task")
export type Options={maxEntries:number?,maxDepth:number?,includeHidden:boolean?}
export type Entry={key:string,name:string,path:string,bytes:number,directory:boolean,children:number}
export type Query={offset:number?,limit:number?,directoriesOnly:boolean?,search:string?}
export type Page={total:number,entries:{Entry}}
export type Snapshot={
    id:number,root:Entry,files:number,directories:number,truncated:boolean,skipped:number,links:number,
    children:(Snapshot,string,Query?)->task.Task<Page>,
    largest:(Snapshot,Query?)->task.Task<Page>,close:(Snapshot)->task.Task<boolean>,
}
return (nil::any) :: {
    scan:(string,Options?,((number)->())?)->task.Task<Snapshot>,
    size:(number)->string,
}

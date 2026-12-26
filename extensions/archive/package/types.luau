--!strict
local task=require("@sdk/task")
type Progress = ((number)->())?
export type File={path:string,name:string?}
export type Entry={name:string,directory:boolean,bytes:number,compressed:number}
export type Summary={count:number,bytes:number}
export type Page={total:number,bytes:number,entries:{Entry}}
return (nil::any) :: {
    create:(string,{File},Progress)->task.Task<Summary>,
    list:(string,{offset:number?,limit:number?}?,Progress)->task.Task<Page>,
    extract:(string,string,{string}?,Progress)->task.Task<Summary>,
}

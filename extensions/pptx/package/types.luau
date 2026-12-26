--!strict
local task=require("@sdk/task")
type Progress = ((number) -> ())?
export type Window = {offset:number?,limit:number?}
export type Slide = {index:number,title:string,paragraphs:{string},notes:{string},hidden:boolean}
export type Page = {total:number,slides:{Slide}}
export type Replacement = {find:string,text:string,slide:number?,includeNotes:boolean?}
export type Result = {matches:number,parts:number}
return (nil::any) :: {
    read:(string,Window?,Progress)->task.Task<Page>,
    replace:(string,string,Replacement,Progress)->task.Task<Result>,
}

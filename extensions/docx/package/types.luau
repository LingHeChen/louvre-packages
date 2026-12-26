--!strict
local task=require("@sdk/task")
type Progress = ((number) -> ())?
export type Window = {offset:number?,limit:number?}
export type Paragraph = {index:number,text:string,inTable:boolean,style:string?}
export type Page = {total:number,tables:number,paragraphs:{Paragraph}}
export type Replacement = {find:string,text:string}
export type Result = {matches:number,parts:number}
return (nil::any) :: {
    read:(string,Window?,Progress)->task.Task<Page>,
    replace:(string,string,Replacement,Progress)->task.Task<Result>,
}

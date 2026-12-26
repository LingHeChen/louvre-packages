--!strict
local task=require("@sdk/task")
export type Options={maxEntries:number?,retries:number?,retryDelayMs:number?}
export type Snapshot<T> = {status:"idle"|"loading"|"success"|"error"|"cancelled",key:string?,
    attempt:number?,data:T?,error:string?,cached:boolean?}
type Readable<T> = {get:(Readable<T>)->T}
export type Query<T> = {
    result:Readable<Snapshot<T>>,
    fetch:(Query<T>,string)->task.Task<Snapshot<T>>,
    refresh:(Query<T>)->task.Task<Snapshot<T>>,
    cancel:(Query<T>)->boolean, invalidate:(Query<T>,string?)->(),dispose:(Query<T>)->(),
}
return (nil::any) :: {new:<T>((string,number)->task.Task<T>,Options?)->Query<T>}

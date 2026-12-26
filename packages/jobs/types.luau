--!strict
local task=require("@sdk/task")
type Read<T> = {get:(Read<T>)->T}
export type Phase="queued"|"running"|"retrying"|"success"|"error"|"cancelled"
export type Snapshot<T> = {id:number,label:string,status:Phase,progress:number,attempt:number,data:T?,error:string?}
export type Job<T> = {
    state:Read<Snapshot<T>>,
    wait:(Job<T>)->task.Task<Snapshot<T>>,
    cancel:(Job<T>)->boolean,
}
export type Report=(number)->()
export type Retry={retries:number?,delayMs:number?}
export type Queue={
    active:Read<number>,waiting:Read<number>,
    submit:<T>(Queue,string,(Report,number)->T,Retry?)->Job<T>,dispose:(Queue)->(),
}
return (nil::any) :: {new:({capacity:number?,concurrency:number?}?)->Queue}

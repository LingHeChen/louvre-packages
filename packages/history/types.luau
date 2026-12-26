--!strict
local ui=require("@sdk/ui")
local task=require("@sdk/task")
export type Options<T> = {limit:number?,restore:((T)->())?,release:((T)->())?}
export type History<T> = {
    current:ui.Computed<T?>,dirty:ui.Computed<boolean>,busy:ui.State<boolean>,
    canUndo:ui.Computed<boolean>,canRedo:ui.Computed<boolean>,
    push:(History<T>,T,string?)->boolean,
    undo:(History<T>)->task.Task<boolean>,redo:(History<T>)->task.Task<boolean>,
    markSaved:(History<T>)->(),dispose:(History<T>)->(),
}
return (nil::any) :: {new:<T>(T,Options<T>?)->History<T>}

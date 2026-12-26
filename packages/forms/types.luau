--!strict
local ui=require("@sdk/ui")
local task=require("@sdk/task")
export type Values={[string]:any}
export type Rule=(any,Values)->string?
export type Form={
    dirty:ui.Computed<boolean>,submitting:ui.Computed<boolean>,valid:ui.Computed<boolean>,
    failure:ui.State<string?>,
    values:(Form)->Values,set:(Form,string,any)->(),field:(Form,string)->ui.State<any>,
    error:(Form,string)->string?,validate:(Form)->boolean,reset:(Form)->(),cancel:(Form)->(),
    submit:(Form,(Values)->())->task.Task<boolean>?,
}
return (nil::any) :: {
    new:(Values,{[string]:Rule}?)->Form,
    required:(string?)->Rule,matches:(string,string?)->Rule,
}

--!strict
export type Step={name:string,run:()->()}
export type Spy={calls:{{[number]:any,n:number}},record:(...any)->(),reset:()->()}
return (nil::any) :: {
    equal:(any,any,string?)->(),same:(any,any,string?)->(),
    raises:(()->(),string?)->(),spy:()->Spy,
    run:({Step})->number,eventually:(()->boolean,number?,number?)->(),
}

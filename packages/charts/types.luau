--!strict
local ui = require("@sdk/ui")
export type Options = {id:string?,label:string,values:{number},width:number?,height:number?,
    color:string?,negativeColor:string?,baseline:boolean?,empty:string?}
type Chart = (Options) -> ui.Node
return (nil::any) :: {Bar:Chart, Line:Chart, Sparkline:Chart}

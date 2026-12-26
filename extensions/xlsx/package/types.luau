--!strict
local task = require("@sdk/task")
type Progress = ((number) -> ())?
type Revision = {revision:number}
export type Filter = {column:number, value:string?, op: ("contains"|"equal"|"excludes"|"greater"|"atLeast"|"less"|"atMost"|"notEqual"|"empty"|"nonEmpty"|"duplicate")?}
export type View = {sheet:number?, header:boolean?, firstColumn:number?, columns:number?,
    filter:Filter?, sort:number?, descending:boolean?, totalColumn:number?}
export type Window = View & { offset:number?, limit:number? }
export type Page = {rows:{{key:string,cells:{string}}},total:number,summary:number,
    numbers:number,headers:{string},cached:boolean,revision:number}
export type Write = {sheet:number?, row:number?, column:number?,values:{{string|number}}}
export type Clean = {operation:"deduplicate"|"split"|"highlight", sheet:number?,header:boolean?,
    trim:boolean?, ignoreCase:boolean?, firstColumn:number?, lastColumn:number?, keys:{number}?,
    keepLast:boolean?,byRow:boolean?,append:boolean?,quotes:boolean?,merge:boolean?,delimiter:string?}
export type Preview = {token:number,rows:number,affected:number,groups:number,
    skippedBlank:number,conflicts:number,formulas:number,needsConfirmation:boolean,
    examples:{{row:number,column:number,matchRow:number?,fields:{string}}},
    firstColumn:number,lastColumn:number,revision:number}
export type Book = {
    id:number,active:number,sheets:{{name:string,hidden:boolean}},
    page:(Book,Window?,Progress)->task.Task<Page>,
    write:(Book,Write,Progress)->task.Task<Revision>,
    saveAs:(Book,string,Progress)->task.Task<boolean>,
    export:(Book,string,View?,Progress)->task.Task<{total:number}>,
    snapshot:(Book)->task.Task<number>,
    restore:(Book,number)->task.Task<Revision>,
    forget:(Book,number)->task.Task<boolean>,
    close:(Book)->task.Task<boolean>,
}
return (nil::any) :: {
    create:()->task.Task<Book>,
    open:(string,Progress)->task.Task<Book>,
    clean:{
        preview:(Book,Clean,Progress)->task.Task<Preview>,
        apply:(Book,number,boolean?)->task.Task<Revision>,
        discard:(Book,number)->task.Task<boolean>,
    },
}

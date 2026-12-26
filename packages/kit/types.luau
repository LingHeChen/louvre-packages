--!strict
local ui=require("@sdk/ui")
type Node=ui.Node
type Text=ui.Prop<string>
export type ButtonProps={
    id:string?, text:Text?, label:Text?, icon:Node?, width:number?,
    variant:("primary"|"secondary"|"quiet")?, disabled:ui.Prop<boolean>?,
    shortcut:string?, autofocus:boolean?, onClick:(()->())?,
}
export type Item={key:string, text:Text, icon:Node?, disabled:ui.Prop<boolean>?}
type Group={id:string?,title:Text?,description:Text?,gap:number?,[number]:Node}
return (nil::any) :: {
    Button:(ButtonProps)->Node, Toolbar:(Group)->Node, Section:(Group)->Node,
    Sidebar:({id:string,selected:ui.State<string>,items:{Item},width:number?,
              title:Text?,footer:Node?,onChange:((string)->())?})->Node,
    Setting:({id:string?,title:Text,description:Text?,control:Node})->Node,
    Empty:({id:string?,title:Text,description:Text?,action:Node?,icon:Node?})->Node,
    Notice:({id:string?,text:Text,tone:("info"|"error"|"success")?,icon:Node?,action:Node?})->Node,
    Loading:({id:string?,text:Text?,progress:ui.Prop<number>?})->Node,
}

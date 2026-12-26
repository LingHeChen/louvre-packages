--!strict
local request=require("./request")
type Progress = ((number) -> ())?
return {
    read=function(path:string, options:any?, progress:Progress)
        return request({op="read",path=path,options=options},progress)
    end,
    replace=function(path:string, output:string, options:any, progress:Progress)
        return request({op="replace",path=path,output=output,options=options},progress)
    end,
}

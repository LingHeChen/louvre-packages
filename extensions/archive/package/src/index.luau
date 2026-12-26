--!strict
local request=require("./request")
type Progress = ((number)->())?
return {
    create=function(path:string, files:{any}, progress:Progress)
        return request({op="create",path=path,files=files},progress)
    end,
    list=function(path:string, options:any?, progress:Progress)
        return request({op="list",path=path,options=options},progress)
    end,
    extract=function(path:string,destination:string,names:{string}?,progress:Progress)
        return request({op="extract",path=path,destination=destination,names=names},progress)
    end,
}

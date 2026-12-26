--!strict
local request=require("./request")
local function scan(path:string, options:any?, progress:((number)->())?)
    return async(function():any
        local result=await(request({op="scan",path=path,options=options},progress))
        local id=result.id
        function result:children(key:string, page:any?)
            return request({op="children",id=id,key=key,options=page},nil)
        end
        function result:largest(page:any?)
            return request({op="largest",id=id,options=page},nil)
        end
        function result:close() return request({op="close",id=id},nil) end
        return table.freeze(result)
    end)
end
local function size(bytes:number):string
    assert(bytes>=0 and bytes<math.huge,"invalid byte count")
    local units={"B","KiB","MiB","GiB","TiB","PiB"}
    local i=1
    while bytes>=1024 and i<#units do
        bytes/=1024
        i+=1
    end
    if i==1 then return string.format("%d B",bytes) end
    return string.format("%.1f %s",bytes,units[i])
end
return {scan=scan,size=size}

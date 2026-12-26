--!strict
local request = require("./request")
type Progress = ((number) -> ())?
local function document(command: any, progress: Progress)
    return async(function(): any
        local meta = await(request(command, progress))
        local id = meta.id
        local book: any = { id = id, active = meta.active, sheets = meta.sheets }
        function book:page(options: any?, callback: Progress)
            return request({op="page", id=id, options=options}, callback)
        end
        function book:write(options: any, callback: Progress)
            return request({op="write", id=id, options=options}, callback)
        end
        function book:saveAs(path: string, callback: Progress)
            return request({op="save", id=id, path=path}, callback)
        end
        function book:export(path: string, options: any?, callback: Progress)
            return request({op="export", id=id, path=path, options=options}, callback)
        end
        function book:snapshot()
            return request({op="snapshot",id=id},nil)
        end
        function book:restore(version:number)
            return request({op="restore",id=id,version=version},nil)
        end
        function book:forget(version:number)
            return request({op="forget",id=id,version=version},nil)
        end
        function book:close()
            return request({op="close", id=id}, nil)
        end
        return table.freeze(book)
    end)
end
return {
    create = function() return document({op="create"}, nil) end,
    open = function(path: string, progress: Progress)
        return document({op="open", path=path}, progress)
    end,
    clean = {
        preview = function(book: any, options: any, progress: Progress)
            return request({op="preview", id=book.id, options=options}, progress)
        end,
        apply = function(book: any, token: number, confirm: boolean?)
            return request({op="apply", id=book.id, token=token, confirm=confirm}, nil)
        end,
        discard = function(book: any, token: number)
            return request({op="discard", id=book.id, token=token}, nil)
        end,
    },
}

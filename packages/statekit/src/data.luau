--!strict
-- Values crossing a store boundary must stay immutable. Reject cycles and
-- non-data tables, and never freeze the caller's copy.
local function copy(value: any, stack: {[any]: boolean}, depth: number, memo: {[any]: any}): any
    local kind = type(value)
    if kind == "number" then
        assert(value > -math.huge and value < math.huge, "expected a finite state value")
        return value
    end
    if kind == "boolean" or kind == "string" then return value end
    assert(kind == "table" and getmetatable(value) == nil, "expected plain state data")
    assert(depth < 64 and not stack[value], "cyclic or deeply nested state data")
    if memo[value] then return memo[value] end
    stack[value] = true
    local result: {[any]: any} = {}
    local count, last, strings = 0, 0, false
    for k, v in pairs(value) do
        if type(k) == "string" then
            strings = true
        else
            assert(type(k) == "number" and k >= 1 and k % 1 == 0, "invalid array key")
            count += 1
            last = math.max(last, k)
        end
        result[k] = copy(v, stack, depth + 1, memo)
    end
    assert(count == 0 or (not strings and last == count), "expected a dense array or a string-keyed table")
    stack[value] = nil
    memo[value] = table.freeze(result)
    return result
end

return function(value: any): any
    return copy(value, {}, 0, {})
end

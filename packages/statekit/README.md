# statekit

多个页面或组件共享一份响应式数据。纯 Luau，使用 Louvre 的状态图，不需要额外的原生扩展。将下面的 `useCart` 定义放进单独的模块并返回它，列表页、详情页和工具栏都能使用同一实例。

```luau
local ui = require("ui")
local statekit = require("statekit")

local useCart = statekit.define("cart", function(s: statekit.Context)
    local count = s:state("count", 0, function(n: number) return n >= 0 end)
    local total = s:computed(function() return "合计 ¥" .. tostring(count:get() * 29) end)
    return {
        count = count,
        total = total,
        add = function() count:set(count:get() + 1) end,
    }
end)

local cart = useCart()
return ui.Column {
    gap = 12,
    ui.Text { id = "total", text = cart.total },
    ui.Button { id = "add", text = "加入购物车", onClick = cart.add },
    ui.Button { id = "clear", text = "清空", onClick = function() cart:reset() end },
}
```

## 定义与作用域

- `statekit.define(id, setup)` 返回一个使用函数，例如 `useCart`。在当前 Luau 运行时第一次调用时初始化，此后返回同一实例。把定义放在模块顶层。请在入口或页面初始化时首次取实例，渲染和属性绑定保持只读。
- `statekit.scope()` 创建独立作用域。传给 `useCart(scope)` 可隔离不同工作区或测试数据。组合其他模型时用 `useOther(s.scope)`，避免回到默认实例。循环初始化和同一作用域的重名定义会报错。
- `statekit.scope("workspace")` 还会为数字、布尔值和字符串分配稳定的热更新键。命名空间在同一窗口中应保持唯一，每次启动只在入口创建一次。热更新时会在首帧前按新规则校验恢复的值，校验失败的字段单独回到初值。表随代码重载重新初始化，持久化另行选择。名称和字段名不能包含冒号。
- `s:state(name, initial, validate?)` 创建可绑定到控件 `model` 的字段。校验函数是同步纯函数，成功时返回 `true`。字段保持初始值的 Luau 类型。支持布尔值、有限数值、字符串、连续数组和普通字符串键表。表会递归复制和冻结，修改时使用新表。不要放入文件句柄、函数或任务。
- `s:computed(fn)` 创建按需计算的派生值。普通函数可以作为操作返回，异步操作可使用内置的 `async` 和 `await`。传入 `statekit.Context` 类型后，返回对象会保留字段、派生值和操作的推导类型。

## 实例

| 方法 | 行为 |
| --- | --- |
| `cart:snapshot()` | 返回只读的已声明字段表，不包含派生值和方法 |
| `cart:patch({count = 2})` | 先验证全部输入，再一次提交。按字段替换，不递归合并。未知字段或错误类型直接报错 |
| `cart:subscribe(fn, immediate?)` | 在同一事务中合并变更。回调收到新旧快照，返回停止函数。传入 `true` 会在首次刷新时通知一次，旧快照为 `nil` |
| `cart:revision()` | 提交不同的值或重置时递增，可判断异步读取是否过期 |
| `cart:reset()` | 恢复声明的初值，保留现有订阅 |
| `cart:dispose()` | 移出作用域并停止订阅。下次使用将创建新实例，旧引用的 `active()` 返回 `false` |
| `scope:reset()` / `scope:dispose()` | 重置全部已初始化的实例，或永久释放该作用域 |

上表中的实例方法名和 `active` 为保留成员。字段可只在定义内部持有，对外仅暴露派生值与操作。快照仍包含所有声明的字段。订阅跟随注册时的生命周期，组件内请在 `onMount` 注册。挂载前在应用入口注册的订阅由整个应用持有。

## 可选的本地存储

`statekit.persist(cart, require("store"), { key = "cart", version = 1, fields = {"count"} })` 返回读写对象。复用同一对象以防止并发写入。省略 `fields` 会保存全部字段，建议只列出确实需要记住的内容。默认版本为 1。

在异步任务中使用 `await(prefs:save())`、`await(prefs:load())` 和 `await(prefs:clear())`。保存捕获调用时的快照。记录不存在或读取期间用户做了修改，加载会返回 `false`。版本不符、校验失败和 I/O 错误可以用 `pcall` 捕获。读取时忽略未选择的字段。清除只影响磁盘，重置只影响内存。操作进行时 `prefs.busy` 为真，此时再次请求会报错。页面卸载会取消它发起的任务，已经完成的磁盘写入仍然有效。

[打样复核](../../examples/shared) 展示了路由、输入、同一份状态、显式保存与恢复。[类型接口](types.luau) · [真实 VM 测试](../../tests/runtime/src/statekit.rs)

# testkit

在 Luau 内通过 `run` 顺序执行命名测试。支持 equal、same（递归比较值表）、raises（可选纯文本片段）、spy（保留 nil 和参数数量）和 eventually（在异步作用域内轮询条件）。

[可运行示例](../../examples/checks/src/main.luau) 展示表单验证和异步状态。同步断言可直接用 louvre check 验证。异步断言使用支持 `inspect --replay` 的开发版 CLI 等到完成标记出现，错误会让命令退出。默认检查器不打印输入内容。

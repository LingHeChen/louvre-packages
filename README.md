# Louvre Packages

Louvre UI 的独立包。使用预编译 Louvre CLI 运行示例，无需安装 Rust。

```sh
louvre sync examples/studio --offline --locked
louvre run examples/studio
louvre build examples/studio
```

![白页写作台的原生窗口](docs/studio.png)

| 包 | 用途 |
| --- | --- |
| [kit](packages/kit) | 侧栏、工具栏、设置、提示、按钮和加载状态 |
| [icons](packages/icons) | 40 个可按名称裁剪的 Canvas 图标 |
| [query](packages/query) | 异步加载、同键去重、取消、重试和有界缓存 |
| [forms](packages/forms) | 字段绑定、联动校验、提交保护和未保存状态 |
| [testkit](packages/testkit) | 断言、调用记录、异步条件测试 |

直接从已有的 Louvre 项目运行 `louvre add kit --path ../louvre-packages/packages/kit --offline`，按目录位置调整路径。预编译包可用 `louvre add kit --registry ../louvre-packages/dist/registry.toml --offline`。纯 Luau 包无原生授权要求。

## 验证

使用开发版 CLI。普通校验及打包不需要 Luau 工具链。事件回放需要 `louvre inspect --replay`，可用 `louvre help` 检查。

```sh
louvre inspect examples/studio --replay examples/studio/replay.json --json
louvre sync examples/checks --offline --locked
louvre inspect examples/checks --replay examples/checks/replay.json
```

维护者可使用 Python 3.11 或更新版本执行 `python3 scripts/pack.py` 和 `python3 scripts/verify.py`。后者通过本地注册表安装到临时项目，锁定重装，重放事件，删除源码及 CLI 副本后检查各个成品。设置 `LOUVRE` 指向 CLI 的绝对路径，设置 `LUAU_ANALYZE` 后可用 `python3 scripts/check_types.py` 检查实现和声明。`cargo test --locked` 使用真实 Louvre VM 验证组件卸载、键盘事件和异步竞态。

采用 [MITNC-1.0](LICENSE)。

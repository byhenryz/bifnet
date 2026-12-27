# bifnet 实施路线图（ROADMAP）

> 执行规范：按里程碑顺序推进，每个里程碑先写验收测试（红）→ 最小实现（绿）→ 三端 `--deny-warn` 复跑 → 更新本表“状态与证据”→ `git commit`。接手方直接从首个非“已完成”行继续。

| 里程碑 | 前置依赖 | 任务与产出 | PRD 验收项 | 验证方式 | 状态与证据 |
| :--- | :--- | :--- | :---: | :--- | :--- |
| **M0 工程初始化** | Gate 0 通过 | 独立 `git init -b main`，初始化 `byhenryz/bifnet` 模块、`src/{model,graph,infer,io,cmd/main}` 骨架与公开 GitHub 仓 | — | 三端 `moon check/test --deny-warn` + Native 构建 | 已完成（三端 `check/test --deny-warn` 1/1 全绿，Native CLI 构建通过） |
| **M1 `.bif` 解析与 DAG/CPT 强校验** | M0 | 实现 `.bif` 词法语法解析器、变量状态索引、环检测（输出环路）与 CPT 完整性/归一化校验 | R1, R3 | 三端单元测试（Burglary/Asia 解析 + 各类非法模型拒绝） | 已完成（三端 `check/test --deny-warn` 6/6 全绿；覆盖 Burglary/Asia、特殊 token、行主序 `table`、往返序列化、环路路径与全部非法模型/证据拒绝） |
| **M2 Bayes-Ball d-分离、激活路径与三角化** | M1 | 实现 Bayes-Ball、最短简单激活路径回溯、独立路径检验、Markov Blanket、道德化与 Min-Fill 三角化 | R2, R4 | 三端单元测试（链/分叉/对撞/对撞后代 + 独立路径自检） | 已完成（三端 `check/test --deny-warn` 10/10 全绿；覆盖 Burglary/Asia 链/分叉/对撞/后代/多节点/交集、独立路径自检、Markov Blanket、道德化、Min-Fill 三角化与 RIP 验证） |
| **M3 VE、Shafer-Shenoy 团树、MPE 与 200 组穷举性质测试** | M2 | 实现对数缩放 `Factor`、VE、Shafer-Shenoy 团树（含 RIP 校验）、对数域 MPE、暴力联合分布 `verify` 及 200 组三端随机网络测试 | R1, R3, R4, R5 | 三端 `moon test --deny-warn` 全绿（200/200 误差 $<10^{-12}$）；交 Gate 1 | 已完成（三端 `check/test --deny-warn` 15/15 全绿；R1 黄金值、R3 矛盾证据/50 节点极端下溢/默认 1M 树宽护栏/篡改拒绝、R4 RIP 与跨团误差 $<10^{-12}$、R5 200/200 随机网 + 600 次 d-分离对拍全部 $<10^{-12}$ 通过） |
| **M4 JSON IO、Native CLI、`pgmpy` 对拍与文档** | Gate 1 通过 | 实现 `src/io`、`src/cmd/main`（`validate`/`dsep`/`infer`/`mpe`/`verify` + `file_io.c`）、4 组 `examples/`、`scripts/oracle_bifnet.py`（`pgmpy` 对拍标准网 + 30 组随机网）与 `README.mbt.md` | R6 | 四端零警告 + `python3 scripts/oracle_bifnet.py` + 断管/同文件回归；交 Gate 2 | 已完成（`moonc v1.0.0-rc3+59b6157b9`：`wasm`/`wasm-gc`/`js`/`native` debug & `--release` 均 21/21 `--deny-warn` 全绿 + 根门面与 `README.mbt.md` 可执行文档测试 + Native release 构建 + `pgmpy 1.1.2` 对拍 7/7 标准网最大误差 `5.05e-15`、30/30 随机大网最大误差 `5.00e-15` + 5 组样例/同文件保护/`SIGPIPE` 退出码 `2` + Ubuntu/macOS CI + `z2823253773-p/bifnet` `moon publish --dry-run` 通过） |

# bifnet 验收审查记录（REVIEW）

> 本文件仅由**策划 / 方向 / 验收对话（Antigravity）**维护，作为与实现对话（Codex）之间的唯一验收放行与返工清单。

## Gate 0：立项前审查（PROPOSAL + PRD）

**状态：通过（2026-12-13 UTC / 2026-12-12 America/Phoenix）。放行 M0–M3。** 模块名定为 `byhenryz/bifnet`，拟用独立公开仓库 `https://github.com/byhenryz/bifnet`（由 M0 创建）。按排期在 P1（`aiskit`）交付后启动 M0–M3，M3 完成后交 Gate 1。

### Mooncakes 全量查重证据

- **公开索引快照**：2026-12-13 UTC 拉取官方全量接口 `https://mooncakes.io/api/v0/modules/all`，共 **4,428 条**模块记录（含 154 条已撤回，4,274 条有效）。原始响应 SHA-256 为 `1faec225fc8b0baf5394d4a9390c2d5dfe8523b3ef8b3eb8ca3d80fad2e7e0d3`。
- **名称查重**：核对 `bifnet`、`bayesnet`、`cliquetree` 等拟用名，精确命中 **0**，子串命中 **0**。
- **语义与同类查重**：遍历全部 4,428 条记录的名称、描述、关键词与仓库地址，检索 `bayesian network`、`bayes net`、`bif`、`xmlbif`、`junction tree`、`clique tree`、`d-separation`、`variable elimination`、`markov blanket`、`贝叶斯网`、`概率图` 等中英文术语，命中 **0**。宽筛 `bayes` / `belief` 命中的 4 个远邻包核对如下：

| 相近模块 | 已核实能力 | 与 `bifnet` 边界 |
| --- | --- | --- |
| `clbbbb/bayes-shift` | 流式数值数据在线变点检测。 | 不含贝叶斯网络 DAG、`.bif` 解析或概率图推理。 |
| `tyytyy68/moon-bayes-kit` | 可组合单变量共轭贝叶斯在线更新。 | 不含多变量 CPT、d-分离、变量消元或团树校准。 |
| `code3055/moonmentor` | 离线 MoonBit 学习辅导工具。 | 非通用概率图模型库。 |
| `red6667/moonldpc` | 二进制稀疏校验码 LDPC 软判决译码。 | 通信纠错码译码器，非离散贝叶斯网络引擎。 |

结论：在该快照公开元数据中，**0 撞名、0 直接同类**。

### 规格与黄金数值核验

- Gate 0 以独立 Python 暴力联合枚举（32 组联合状态）核验了 PRD R1 的全部 Burglary-Alarm 解析值：
  - `P(J=T, M=T) = 0.002084100239`
  - `P(B=T | J=T, M=T) = 0.284171835364`、`P(E=T | J=T, M=T) = 0.176066838405`、`P(A=T | J=T, M=T) = 0.760692038863`
  - `MPE(J=T, M=T) = (B=F, E=F, A=T, J=T, M=T)`，联合概率 `0.000628111260`，条件概率 `0.301382461480`
  - Explaining-away：`P(B=T | A=T) = 0.373551228282` → `P(B=T | A=T, E=T) = 0.003268423588`。

### M0–M3 交接要点

- **M0**：独立 `git init -b main`，初始化 `byhenryz/bifnet` 与 4 核心包（`model`/`graph`/`infer`/`io`）+ 1 薄 Native CLI（`cmd/main`），零外部 Mooncakes 依赖。
- **M1–M2**：实现 `.bif` 解析与 DAG/CPT 强校验，以及带最短简单激活路径回溯的 Bayes-Ball 与独立路径检验器。注意激活路径不能包含重复节点（简单路径）。
- **M3**：同时实现 `ve`、Shafer-Shenoy `jt`（含对数缩放防下溢与 RIP 自检）、对数域 `mpe` 与小网暴力联合枚举 `verify`，跑通 200 组三端随机网络性质测试后交 Gate 1。

## Gate 1：核心算法闭环审查（M3 结束后）

- **状态**：**通过（2026-12-27）**
- **复核环境**：`moon 0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9`（已按最新验收要求升级至 `>= 1.0.0-rc3` 与 `moon.mod`）
- **核验结果**：
  - `moon check --target all --deny-warn` 零警告通过；
  - `moon test --target all --deny-warn` 与 `moon test --target all --release --deny-warn` 在 `wasm`、`wasm-gc`、`js`、`native` 四端均 **21/21** 全绿（含 R1 Burglary-Alarm 黄金值、R2 d-分离与 Markov Blanket、R3 非法模型/50 节点防下溢/1M 树宽护栏/篡改报告拒绝、R4 RIP 与跨团误差 `< 1e-12` 及四端逐字节一致 JSON、R5 200/200 随机网络 + 600 次 d-分离与暴力枚举误差 `< 1e-12`、根门面包 `src/bifnet.mbt` 与 `README.mbt.md` 可执行文档测试）；
  - `PRD.md` 与 `PROPOSAL.md` 保持冻结无改动。

## Gate 2：最终交付模拟评审（M4 结束后）

- **状态**：**通过（2026-12-27），放行 GitHub 公开推送与 Mooncakes.io 发布**
- **核验结果**：
  - `moon fmt && moon info` 产物干净（含 `pkg.generated.mbti` 公共接口文件与 `.moonignore` 打包过滤）；
  - `moon build --target native --release --deny-warn` 成功产出原生 CLI（`_build/native/release/build/cmd/main/main.exe`）；
  - 独立运行 `scripts/oracle_bifnet.py`（`pgmpy 1.1.2`）：7/7 标准 `bnlearn` 网络（含 20 节点 `child`、37 节点 `alarm`）最大误差 `5.05e-15`；30/30 随机较大网络（12–25 节点、90 次 d-分离）最大误差 `5.00e-15`；5 组 `examples/`、退出码 `0/1/2`、原子落盘、软硬链接同文件保护与 `SIGPIPE` 退出码 `2` 全绿；
  - 按最新十二月赛 9 条验收指南自查全项达标（`moonc >= 1.0.0-rc3`、公开仓库、根门面与清晰目录、`README.mbt.md` 可复现示例、GitHub Actions CI、完整测试与外部对拍、`z2823253773-p/bifnet` 发布至 `mooncakes.io`、`Apache-2.0` 开源许可）。

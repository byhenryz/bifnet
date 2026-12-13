# bifnet

纯 MoonBit 实现的离散贝叶斯网络（`.bif` / JSON）解析、Bayes-Ball d-分离与最短简单激活路径证据链、变量消元（VE）与 Shafer-Shenoy 团树（Junction Tree）精确推理、对数域 MPE 求解及独立暴力核验库与原生命令行工具。

模块名：`byhenryz/bifnet` · 许可证：`Apache-2.0` · **零外部 Mooncakes 依赖**（仅依赖 `moonbitlang/core`）。

## 架构概览（4 核心包 + 1 薄 Native CLI）

| 包 | 职责 | 支持后端 |
| --- | --- | --- |
| `src/model` | `.bif` 词法/语法解析与往返序列化、DAG 环检测（输出具体环路）、Kahn 字典序拓扑序、CPT 完整性与行和容差（`<= 1e-6`，不静默篡改原值）校验、证据解析。 | Native、JS、Wasm-GC |
| `src/graph` | 祖先集合预计算、Bayes-Ball 层级 BFS d-分离与最短简单激活路径回溯、独立逐跳路径检验 `verify_active_trail`、Markov Blanket、道德化、Min-Fill 三角化与带 RIP 校验的团树/团森林。 | Native、JS、Wasm-GC |
| `src/infer` | 对数缩放密集 `Factor`（50+ 节点防下溢）、Min-Fill 变量消元（VE）、Shafer-Shenoy 两趟团树/森林校准（无 0/0 除法）、对数域 Max-Product MPE（声明序字典序平局确定性）、规模护栏（默认 `1,000,000` 表项）与独立暴力联合枚举 `verify`（`<= 65,536` 状态）。 | Native、JS、Wasm-GC |
| `src/io` | 纯 MoonBit 14 位有效数字规范浮点格式化（Native/JS/Wasm-GC 逐字节一致）、JSON 模型编解码与 JSON/文本报告格式化和解析。 | Native、JS、Wasm-GC |
| `src/cmd/main` | 薄 Native CLI（`validate` / `dsep` / `infer` / `mpe` / `verify`），严格退出码 `0 / 1 / 2`，POSIX C 文件桩 `file_io.c`（原子写、设备/inode 同文件防覆写、`SIGPIPE` 退出 `2`）。 | Native |

## 快速构建与三端测试

```bash
moon check --target native --deny-warn
moon test  --target native --deny-warn
moon check --target js --deny-warn
moon test  --target js --deny-warn
moon check --target wasm-gc --deny-warn
moon test  --target wasm-gc --deny-warn
moon build --target native --deny-warn
```

## CLI 使用示例

编译后原生可执行文件位于 `_build/native/debug/build/cmd/main/main.exe`（或直接通过 `moon run --target native src/cmd/main -- ...` 调用）：

```bash
# 1. 校验 .bif 或等价 JSON 贝叶斯网络（退出码 0）
moon run --target native src/cmd/main -- validate examples/burglary.bif --json
moon run --target native src/cmd/main -- validate examples/burglary.json --json

# 含环模型报错并输出具体环路（退出码 2）
moon run --target native src/cmd/main -- validate examples/cyclic_invalid.bif

# 2. Bayes-Ball d-分离与 Markov Blanket
# 条件独立 -> 退出码 0
moon run --target native src/cmd/main -- dsep examples/burglary.bif --x B --y E --json
# 对撞后代 J 打开路径 B -> A <- E -> 退出码 1 并输出最短简单激活路径见证
moon run --target native src/cmd/main -- dsep examples/burglary.bif --x B --y E --given J --json
# Markov Blanket -> 退出码 0
moon run --target native src/cmd/main -- dsep examples/burglary.bif --markov-blanket A --json

# 3. 精确后验推理（默认 --method jt，可选 --method ve）与独立暴力核验
moon run --target native src/cmd/main -- infer examples/burglary.bif \
  --query B,E,A --evidence J=T,M=T --method jt --json --out /tmp/burglary_infer.json
moon run --target native src/cmd/main -- verify examples/burglary.bif \
  --report /tmp/burglary_infer.json --json

# 4. 最可能解释（MPE）与独立暴力核验
moon run --target native src/cmd/main -- mpe examples/burglary.bif \
  --evidence J=T,M=T --json --out /tmp/burglary_mpe.json
moon run --target native src/cmd/main -- verify examples/burglary.bif \
  --report /tmp/burglary_mpe.json --json
```

### 退出码契约

- `0`：`validate` 通过、`dsep` 判定条件独立（或 `--markov-blanket` 成功）、`infer`/`mpe` 成功或 `verify` 通过。
- `1`：`dsep` 判定不独立（附带最短简单激活路径见证）、证据严格零概率矛盾（`ImpossibleEvidence`）、表项规模超限（`TreewidthLimitExceeded`）或 `verify` 发现结果与独立重算不符。
- `2`：CLI 参数错误、`.bif`/JSON 语法错误、含环或 CPT 归一化失败、未知变量/状态、冲突证据、文件读写失败、同文件（含符号链接/硬链接）写冲突或 stdout 断管（`SIGPIPE`）。

## 外部 `pgmpy` 对拍与实测结果

安装依赖后可完全离线运行外部对拍与 CLI 回归套件（读取 `examples/burglary.bif` 及 `pgmpy` 内置的 6 个标准 `bnlearn` `.bif.gz` 模型）：

```bash
python3 -m pip install -r scripts/requirements-oracle.txt
moon build --target native --deny-warn
python3 scripts/oracle_bifnet.py
```

本地实测验证结果（MoonBit `0.1.20260713` / `moonc v0.10.4+2cc641edf` + `pgmpy 1.1.2`）：

- **三端单元测试**：Native / JS / Wasm-GC 均 `18/18` 通过、`0` 警告（含 R1 Burglary-Alarm 黄金值、R2 Burglary/Asia d-分离与 Markov Blanket、R3 全部非法模型/50 节点极端下溢链/默认 1M 树宽护栏/篡改报告拒绝、R4 RIP 与跨团误差 `< 1e-12` 及三端 JSON 逐字节快照一致、R5 200/200 随机网络 + 600 次 d-分离与暴力枚举误差 `< 1e-12`）。
- **R6 `pgmpy` 外部对拍（7 个标准 `bnlearn` 网络）**：
  - `burglary`（5 节点 4 边）：`max|bifnet-pgmpy| = 6.94e-18`，`max|jt-ve| = 0.00e+00`
  - `asia`（8 节点 8 边）：`max|bifnet-pgmpy| = 1.11e-16`，`max|jt-ve| = 0.00e+00`
  - `cancer`（5 节点 4 边）：`max|bifnet-pgmpy| = 3.83e-15`，`max|jt-ve| = 0.00e+00`
  - `earthquake`（5 节点 4 边）：`max|bifnet-pgmpy| = 4.00e-15`，`max|jt-ve| = 0.00e+00`
  - `sachs`（11 节点 17 边）：`max|bifnet-pgmpy| = 4.66e-15`，`max|jt-ve| = 0.00e+00`
  - `child`（20 节点 25 边）：`max|bifnet-pgmpy| = 5.05e-15`，`max|jt-ve| = 9.99e-15`
  - `alarm`（37 节点 46 边）：`max|bifnet-pgmpy| = 4.88e-15`，`max|jt-ve| = 9.99e-16`
- **R6 30 组随机较大网络（12–25 节点，90 次 d-分离）**：`30/30` 全部通过，`max|bifnet-pgmpy| = 5.00e-15`，`max|jt-ve| = 1.01e-14`，MPE 联合概率与 d-分离 / Markov Blanket 100% 一致。
- **CLI 回归**：5 组 `examples/`、退出码 `0/1/2`、篡改报告拒绝、原子落盘、直接/软链/硬链同文件保护（针对输入模型及 `--report`）与 `SIGPIPE` 断管退出 `2` 全部通过。

详细需求与设计见 [PRD.md](PRD.md)、[TECH_DESIGN.md](TECH_DESIGN.md)、[ROADMAP.md](ROADMAP.md) 与 [REVIEW.md](REVIEW.md)。

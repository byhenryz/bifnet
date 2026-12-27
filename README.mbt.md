# bifnet

纯 MoonBit 实现的离散贝叶斯网络（`.bif` / JSON）解析、Bayes-Ball d-分离与最短简单激活路径证据链、变量消元（VE）与 Shafer-Shenoy 团树（Junction Tree）精确推理、对数域 MPE 求解及独立暴力核验库与原生命令行工具。

- **Package Registry**: [z2823253773-p/bifnet on mooncakes.io](https://mooncakes.io/docs/z2823253773-p/bifnet)
- **GitHub Repository**: [https://github.com/byhenryz/bifnet](https://github.com/byhenryz/bifnet)
- **Toolchain**: MoonBit `moonc >= 1.0.0-rc3` · 零外部 Mooncakes 依赖（仅依赖 `moonbitlang/core`）· `Apache-2.0`

## 安装方式

### 作为 MoonBit 库引入

```bash
moon add z2823253773-p/bifnet
```

在 `moon.pkg` 中引入根门面包 `"z2823253773-p/bifnet"`（或按需直接引入子包 `model` / `graph` / `infer` / `io`）。

### 从源码构建原生 CLI

```bash
git clone https://github.com/byhenryz/bifnet.git
cd bifnet
moon build --target native --release --deny-warn
```

构建产物位于 `_build/native/release/build/cmd/main/main.exe`（也可通过 `moon run --target native src/cmd/main -- <args>` 直接运行）。

## 核心功能矩阵

| 类别 | 能力范围 |
| --- | --- |
| **模型解析与强校验 (`model`)** | `.bif` 词法/语法解析与无损往返序列化、DAG 环检测（输出具体环路）、Kahn 字典序拓扑序、CPT 完整性与行和容差（`<= 1e-6`，不静默改值）校验、证据解析 |
| **图结构与 d-分离 (`graph`)** | 祖先集合预计算、Bayes-Ball 层级 BFS d-分离与最短简单激活路径回溯、独立逐跳检验 `verify_active_trail`、Markov Blanket、道德化、Min-Fill 三角化与 RIP 校验团树/团森林 |
| **精确推理与核验 (`infer`)** | 对数缩放密集 `Factor`（50+ 节点防下溢）、Min-Fill 变量消元（VE）、Shafer-Shenoy 两趟团树校准（无 0/0 除法）、对数域 Max-Product MPE、默认 100 万表项护栏与独立暴力联合枚举 `verify` |
| **规范 IO 与薄 CLI (`io` / `cmd/main`)** | 纯 MoonBit 14 位有效数字规范浮点格式化（四端逐字节一致）、JSON/文本报告编解码、原生 POSIX 原子落盘、同文件（直连/软硬链接）保护、`SIGPIPE` 退出码 `2` |

## MoonBit 库快速上手（可执行示例）

以下示例会由 `moon test` 直接编译并执行验证：

```mbt check
///|
test "bifnet quickstart: Burglary-Alarm d-separation, JT/VE exact inference, MPE, and brute-force verify" {
  let burglary_bif =
    #|network burglary {}
    #|variable B { type discrete [ 2 ] { T, F }; }
    #|variable E { type discrete [ 2 ] { T, F }; }
    #|variable A { type discrete [ 2 ] { T, F }; }
    #|variable J { type discrete [ 2 ] { T, F }; }
    #|variable M { type discrete [ 2 ] { T, F }; }
    #|probability ( B ) { table 0.001, 0.999; }
    #|probability ( E ) { table 0.002, 0.998; }
    #|probability ( A | B, E ) {
    #|  (T, T) 0.95, 0.05;
    #|  (T, F) 0.94, 0.06;
    #|  (F, T) 0.29, 0.71;
    #|  (F, F) 0.001, 0.999;
    #|}
    #|probability ( J | A ) { (T) 0.9, 0.1; (F) 0.05, 0.95; }
    #|probability ( M | A ) { (T) 0.7, 0.3; (F) 0.01, 0.99; }
  guard @bifnet.parse_bif(burglary_bif) is Ok(net) else { fail("parse") }

  // 1. Bayes-Ball d-separation: B ⊥ E marginally, but B -> A <- E opens given J
  guard @bifnet.d_separated(net, ["B"], ["E"], []) is Ok(d1) else { fail("d1") }
  inspect(d1.independent, content="true")
  guard @bifnet.d_separated(net, ["B"], ["E"], ["J"]) is Ok(d2) else {
    fail("d2")
  }
  inspect(d2.independent, content="false")

  // 2. Exact posterior inference via Shafer-Shenoy Junction Tree & brute-force verify
  let ev : Map[String, String] = { "J": "T", "M": "T" }
  guard @bifnet.infer_jt(net, ["B", "E", "A"], ev) is Ok(rep) else {
    fail("jt")
  }
  inspect(@bifnet.verify_infer_bruteforce(net, ev, rep).passed, content="true")

  // 3. Most Probable Explanation (MPE) & brute-force verify
  guard @bifnet.solve_mpe(net, ev) is Ok(mpe) else { fail("mpe") }
  inspect(@bifnet.verify_mpe_bruteforce(net, ev, mpe).passed, content="true")
}
```

## CLI 使用与可复现样例

退出码契约：
- `0`：`validate` 通过、`dsep` 判定条件独立（或 `--markov-blanket` 成功）、`infer`/`mpe` 成功或 `verify` 通过。
- `1`：`dsep` 判定不独立（附带最短简单激活路径见证）、证据严格零概率矛盾（`ImpossibleEvidence`）、表项规模超限（`TreewidthLimitExceeded`）或 `verify` 发现结果与独立重算不符。
- `2`：CLI 参数错误、`.bif`/JSON 语法错误、含环或 CPT 归一化失败、未知变量/状态、冲突证据、文件读写失败、同文件（含符号链接/硬链接）写冲突或 stdout 断管（`SIGPIPE`）。

```bash
moon build --target native --release --deny-warn
BIN=./_build/native/release/build/cmd/main/main.exe

# 1. 校验 .bif 或等价 JSON 贝叶斯网络（退出码 0）
$BIN validate examples/burglary.bif --json
$BIN validate examples/burglary.json --json

# 含环模型报错并输出具体环路（退出码 2）
$BIN validate examples/cyclic_invalid.bif

# 2. Bayes-Ball d-分离与 Markov Blanket
$BIN dsep examples/burglary.bif --x B --y E --json               # 条件独立 -> 退出码 0
$BIN dsep examples/burglary.bif --x B --y E --given J --json     # 激活路径 B -> A <- E -> 退出码 1
$BIN dsep examples/burglary.bif --markov-blanket A --json        # Markov Blanket -> 退出码 0

# 3. 精确后验推理（默认 --method jt，可选 --method ve）与独立暴力核验
$BIN infer examples/burglary.bif --query B,E,A --evidence J=T,M=T --method jt --json --out /tmp/burglary_infer.json
$BIN verify examples/burglary.bif --report /tmp/burglary_infer.json --json

# 4. 最可能解释（MPE）与独立暴力核验
$BIN mpe examples/burglary.bif --evidence J=T,M=T --json --out /tmp/burglary_mpe.json
$BIN verify examples/burglary.bif --report /tmp/burglary_mpe.json --json
```

## 架构概览

| 包 | 职责 | 支持后端 |
| --- | --- | --- |
| `src/`（根门面） | 面向 `moon add` 用户的统一高层 API 与可执行文档示例 | Wasm / Wasm-GC / JS / Native |
| `src/model` | `.bif` 词法/语法解析与序列化、DAG 环检测、Kahn 拓扑序、CPT 校验、证据解析 | Wasm / Wasm-GC / JS / Native |
| `src/graph` | Bayes-Ball d-分离、最短激活路径回溯与检验、Markov Blanket、Min-Fill 三角化与 RIP 团树 | Wasm / Wasm-GC / JS / Native |
| `src/infer` | 对数缩放 `Factor`、VE、Shafer-Shenoy 团树校准、对数域 MPE 与暴力枚举 `verify` | Wasm / Wasm-GC / JS / Native |
| `src/io` | 14 位有效数字规范浮点格式化、JSON 模型编解码与 JSON/文本报告 | Wasm / Wasm-GC / JS / Native |
| `src/cmd/main` | 薄 Native CLI（`validate`/`dsep`/`infer`/`mpe`/`verify`）与 POSIX `file_io.c` | Native |

## 完整验证与外部 `pgmpy` 对拍

```bash
moon version --all
moon check --target all --deny-warn
moon test --target all --deny-warn
moon test --target all --release --deny-warn
moon build --target native --release --deny-warn

# 外部独立对拍（MIT pgmpy + 7 个标准 bnlearn 网络 + 30 组随机大网 + CLI 回归）
python3 -m pip install -r scripts/requirements-oracle.txt
python3 scripts/oracle_bifnet.py
```

本地实测结果（`moonc v1.0.0-rc3+59b6157b9` + `pgmpy 1.1.2`）：
- **全后端单元测试（debug & `--release`，`--deny-warn`）**：`wasm`、`wasm-gc`、`js`、`native` 均 **21/21** 通过、`0` 警告（含 R1 Burglary-Alarm 黄金值、R2 d-分离与 Markov Blanket、R3 全部非法模型/50 节点极端下溢链/1M 树宽护栏/篡改报告拒绝、R4 RIP 与跨团误差 `< 1e-12` 及跨后端 JSON 逐字节一致、R5 200/200 随机网络 + 600 次 d-分离与暴力枚举误差 `< 1e-12`、根包可执行文档测试）。
- **R6 `pgmpy` 外部对拍（7 个标准 `bnlearn` 网络）**：`burglary`、`asia`、`cancer`、`earthquake`、`sachs`、`child`（20 节点）、`alarm`（37 节点）全部最大绝对误差 `<= 5.05e-15`，`max|jt-ve| <= 9.99e-15`。
- **R6 30 组随机较大网络（12–25 节点，90 次 d-分离）**：`30/30` 全部通过，`max|bifnet-pgmpy| <= 5.00e-15`，MPE 联合概率与 d-分离 / Markov Blanket 100% 一致；5 组 CLI 样例、退出码 `0/1/2`、原子落盘、同文件保护与 `SIGPIPE` 退出 `2` 全绿。

## 许可证与参考声明

- 本项目全部源代码采用 **Apache-2.0** 开源许可证（见 [LICENSE](LICENSE)）。
- 算法依据经典概率图模型文献（Shachter Bayes-Ball、Shafer-Shenoy 团树消息传递、Min-Fill 三角化）独立从零实现，未复制任何第三方代码；示例网络采用经典教学样例（Pearl Burglary-Alarm、Lauritzen-Spiegelhalter Asia），外部验证脚本 `scripts/oracle_bifnet.py` 仅在测试阶段调用 MIT 许可的 `pgmpy` 进行交叉核验。
- 详细需求、设计与审查记录见 [PRD.md](PRD.md)、[TECH_DESIGN.md](TECH_DESIGN.md)、[ROADMAP.md](ROADMAP.md) 与 [REVIEW.md](REVIEW.md)。

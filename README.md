# bifnet

纯 MoonBit 实现的离散贝叶斯网络（`.bif`）解析、Bayes-Ball d-分离证据链、变量消元（VE）与 Shafer-Shenoy 团树（Junction Tree）精确推理、MPE 求解及独立核验库与原生命令行工具。

> 当前处于 **Gate 0 立项完成、待排期启动 M0** 阶段。详见 [PRD.md](PRD.md)、[TECH_DESIGN.md](TECH_DESIGN.md)、[ROADMAP.md](ROADMAP.md) 与 [REVIEW.md](REVIEW.md)。

## 计划交付能力

- **零外部依赖纯 MoonBit 核心库**（Native / JS / Wasm-GC 三端零警告）：
  - `src/model`：`.bif` 语法解析与 DAG/CPT 强校验；
  - `src/graph`：Bayes-Ball 精确 d-分离、最短激活路径见证、Markov Blanket 与 Min-Fill 三角化；
  - `src/infer`：对数防下溢变量消元、Shafer-Shenoy 团树校准、对数域 MPE 与暴力联合分布独立 `verify`；
  - `src/io`：JSON 证据/报告编解码与文本输出。
- **薄 Native CLI**（`src/cmd/main`）：支持 `validate`、`dsep`、`infer`、`mpe`、`verify`，退出码严格区分 `0 / 1 / 2`。
- **外部独立对拍**：`scripts/oracle_bifnet.py` 使用 MIT 许可 `pgmpy` 对拍标准 `bnlearn` 网络与 30 组随机网络。

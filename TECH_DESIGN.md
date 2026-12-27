# bifnet 技术方案与架构

冻结的 [PRD](PRD.md) 定义 R1–R6 和全部外部行为契约。

## 1. 包与数据流（4 核心包 + 1 薄 Native CLI）

| 包 | 职责 | 目标后端 |
| --- | --- | --- |
| `src/model` | `.bif` 词法/语法解析与序列化、变量与状态索引、DAG 环检测、CPT 完整性与行和归一化校验、证据解析。 | Native、JS、Wasm-GC |
| `src/graph` | 祖先预计算、Bayes-Ball BFS d-分离与最短简单激活路径回溯、独立路径合法性检验、Markov Blanket、道德化与 Min-Fill 三角化。 | Native、JS、Wasm-GC |
| `src/infer` | 密集多维 `Factor`（带对数缩放）、变量消元（VE）、Shafer-Shenoy 团树构建与两趟校准（含 RIP 校验）、对数域 Max-Product MPE 与小网络暴力联合枚举 `verify`。 | Native、JS、Wasm-GC |
| `src/io` | JSON 模型/证据/报告读写与人类可读文本报告格式化。 | Native、JS、Wasm-GC |
| `src/cmd/main` | Native CLI 参数解析、退出码映射（`0/1/2`）与 POSIX C 文件桩 `file_io.c`。 | Native |

模块名为 `z2823253773-p/bifnet`（GitHub 仓库 `byhenryz/bifnet`），根包 `src/` 提供统一门面 API，零外部 Mooncakes 依赖。

## 2. 关键实现设计

- **Bayes-Ball 最短简单激活路径**：先反向 BFS 标记 $Z$ 及其全部祖先集合 `has_desc_in_z`。随后在状态 `(node, entered_from_child: Bool)` 上做带节点访问约束的确定性 BFS，扩展邻居按节点名字典序排列，保证找到跳数最短且无重复节点的简单路径；返回前调用独立 `verify_active_trail` 自检。
- **Factor 缩放防下溢**：`Factor` 保存 `{ vars: Array[Int], strides: Array[Int], values: Array[Double], log_scale: Double }`。每次乘法或求和后若最大元素 $m > 0$ 且偏离 1，执行 `values /= m` 与 `log_scale += ln(m)`；若全为 0 则标记零因子并向上传播 `ImpossibleEvidence`。
- **Shafer-Shenoy 团树**：Min-Fill 三角化产生团集合后，过滤非极大团，对极大团构建带权完全图（边权为交集大小），以 Kruskal/Prim 求最大生成森林并验证每个变量的诱导子图连通（RIP）。每个 CPT 按首个包含其全作用域的团确定性归属，执行 Collect → Distribute 两趟消息传递。
- **独立 `verify`**：独立于 VE/JT 内部状态；小网络（$\prod |D_i| \le 65,536$）直接按变量状态混合基数遍历所有联合配置，累加每个配置的 CPT 乘积，独立产出精确后验与 MPE 供比对。

## 3. 公开库入口

```moonbit
// src/model
pub fn parse_bif(input : String) -> Result[BayesNet, ModelError]
pub fn format_bif(net : BayesNet) -> String
pub fn parse_evidence(net : BayesNet, text : String) -> Result[Map[String, String], ModelError]

// src/graph
pub fn d_separated(net : BayesNet, x : Array[String], y : Array[String], given : Array[String]) -> Result[DSepResult, ModelError]
pub fn verify_active_trail(net : BayesNet, x : Array[String], y : Array[String], given : Array[String], trail : ActiveTrail) -> Result[Unit, TrailVerifyError]
pub fn markov_blanket(net : BayesNet, var_name : String) -> Result[Array[String], ModelError]
pub fn build_junction_tree(net : BayesNet) -> JunctionTreeStructure
pub fn verify_rip(jt : JunctionTreeStructure, num_vars : Int) -> Result[Unit, String]

// src/infer
pub fn infer_ve(net : BayesNet, queries : Array[String], evidence : Map[String, String], max_table? : Int = 1_000_000) -> Result[InferReport, InferError]
pub fn infer_jt(net : BayesNet, queries : Array[String], evidence : Map[String, String], max_table? : Int = 1_000_000) -> Result[InferReport, InferError]
pub fn solve_mpe(net : BayesNet, evidence : Map[String, String], max_table? : Int = 1_000_000) -> Result[MpeReport, InferError]
pub fn verify_infer_bruteforce(net : BayesNet, evidence : Map[String, String], report : InferReport, tol? : Double = 1.0e-9) -> VerifyResult
pub fn verify_mpe_bruteforce(net : BayesNet, evidence : Map[String, String], report : MpeReport, tol? : Double = 1.0e-9) -> VerifyResult
pub fn verify_dsep_report(net : BayesNet, report : DSepResult) -> VerifyResult

// src/io
pub fn parse_model_auto(text : String) -> Result[BayesNet, IoError]
pub fn format_canonical_double(x : Double) -> String
pub fn parse_report_json(text : String) -> Result[ParsedReport, IoError]
```

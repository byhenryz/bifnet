# bifnet PRD（v0.1）

**冻结日期 2026-12-13。** R1–R6 是各里程碑的验收契约。设计与路线图中同一行为以本规格为准。

## 1. 使用场景

- `validate` 读取 `.bif` 或等价 JSON 贝叶斯网络，校验变量/状态唯一性、DAG 无环性、父节点合法性与 CPT 行和归一化，输出结构摘要（节点数、边数、最大入度、拓扑序、树宽上界）。
- `dsep` 判定给定条件集 $Z$ 下源集合 $X$ 与目标集合 $Y$ 是否条件独立（$X \perp Y \mid Z$）；若不独立，返回确定性最短**激活路径（active trail）**见证；另支持 `--markov-blanket <Var>` 输出指定节点的 Markov Blanket（父节点、子节点及子节点的其他父节点，按节点名升序）。
- `infer` 在给定观测证据 $E$ 下，使用变量消元（`--method ve`）或 Shafer-Shenoy 团树校准（`--method jt`，默认）计算目标变量的精确后验边缘分布 $P(Q \mid E)$ 及证据概率 $P(E)$。
- `mpe` 计算给定证据 $E$ 下的最可能完整赋值（Most Probable Explanation）$\arg\max_{\mathbf{x} \sim E} P(\mathbf{x})$，返回完整状态映射、联合概率 $P(\mathbf{x}^*)$ 与条件概率 $P(\mathbf{x}^* \mid E)$。
- `verify` 独立核验两类交付物：① 对候选激活路径或 d-分离结论按定义独立逐跳检验（链/分叉/对撞与后代集合）；② 对中小网络（总状态空间 $\prod_i |D_i| \le 65,536$）直接暴力枚举全部联合配置独立重算后验分布或 MPE，拒绝篡改或超容差结果。

本版暂缓：连续变量/线性高斯网络、动态贝叶斯网络（DBN）、从数据学习结构或参数、近似采样（Gibbs/加权似然）、XMLBIF 与 GUI。

## 2. `.bif` 模型与证据契约

- **`.bif` 语法子集**：
  - 支持 `//` 行注释与 `/* ... */` 块注释。
  - `network <name> { ... }`（块内属性可忽略）。
  - `variable <name> { type discrete [ <k> ] { <s1>, <s2>, ... }; }`：支持引号或标识符名称；状态数必须等于 `<k>` 且 $\ge 2$，状态名不可重复，变量名全局唯一。
  - `probability ( <child> ) { table <p1>, <p2>, ...; }`（无父节点）与 `probability ( <child> | <p1>, <p2>, ... ) { (<v1>, <v2>, ...) <q1>, <q2>, ...; ... }`（有父节点，亦支持块内 `table ...;` 行主序展开格式）。
  - 每个变量必须恰好有 1 个 `probability` 定义；父节点必须已声明且不可重复；全部父状态组合必须**无遗漏、无重复**覆盖。
  - 每个概率值必须为有限实数且 $p \in [0.0, 1.0]$，每行概率之和满足 $|\sum_j p_j - 1.0| \le 10^{-6}$（读取时记录校验偏差，若超出 $10^{-6}$ 报错拒绝；通过校验后不再静默篡改原值）。
  - 图必须严格为 DAG（检测自环与有向环，报错返回具体环路径）。
- **证据与查询契约**：
  - 证据格式 `Var=State`（逗号分隔或 JSON 对象）；未知变量、未知状态或同一变量赋予不同状态均报输入错误（退出码 `2`）。
  - 若证据在当前网络下严格零概率（$P(E) = 0$，即出现确定性逻辑矛盾），`infer` 与 `mpe` 返回明确的 `ImpossibleEvidence` 错误（CLI 退出码 `1`，绝不输出 `NaN` / `Infinity`）。
  - 确定性平局规则：拓扑序按 Kahn 算法最小字典序优先；Min-Fill 消元序平局按新添边数最小 → 邻居数最小 → 变量名字典序；MPE 多组严格相等最优解按变量声明顺序的状态索引字典序最小取唯一解。

## 3. 结构分析与精确推理契约

### Bayes-Ball 与最短激活路径

- 给定两两不交或相交的变量集（若 $X$ 与 $Y$ 有交集且交集元素不在 $Z$ 中，存在长度 0 激活路径），一条无向简单路径 $v_0 - v_1 - \dots - v_m$（$v_0 \in X, v_m \in Y$）在给定 $Z$ 下**激活**，当且仅当路径上每个内部三元组 $(v_{i-1}, v_i, v_{i+1})$ 满足：
  - 链（$v_{i-1} \to v_i \to v_{i+1}$ 或反向）或分叉（$v_{i-1} \leftarrow v_i \to v_{i+1}$）：$v_i \notin Z$；
  - 对撞（$v_{i-1} \to v_i \leftarrow v_{i+1}$）：$v_i \in Z$ 或 $v_i$ 存在有向后代在 $Z$ 中。
- `dsep` 使用带方向状态 `(node, incoming_dir)` 的 BFS 求解：若不可达返回 `independent = true`；若可达返回跳数最短（平局按节点名字典序）的**简单**激活路径（无重复节点）及每跳箭头方向（`->` / `<-`），且必须通过独立路径合法性检验。

### 精确推理（VE 与 Shafer-Shenoy 团树）与 MPE

- **变量消元（VE）**：按观测裁剪初始因子；构造 Min-Fill 消元序（仅消去非查询变量）；支持逐因子按最大项缩放（log-scale 维护）避免大规模网络连乘下溢，最终精确还原 $P(Q \mid E)$ 与 $\ln P(E)$ / $P(E)$。
- **Shafer-Shenoy 团树（Junction Tree）**：
  1. 对道德图（Moral Graph）按 Min-Fill 消元三角化，提取全部极大团（Maximal Cliques）作为团树节点；
  2. 以团交集大小（Sepset 宽度，平局按团字典序）构建最大生成树（若原图不连通则生成森林，各连通分量独立校准）；
  3. 验证满足**运行交集性质（Running Intersection Property）**；
  4. 将每个 CPT（及证据指示函数）分配到包含其全部作用域的确定性团节点，执行两趟（Collect → Distribute）Shafer-Shenoy 消息传递（消息传递过程维护对数缩放因子防下溢），校准后任意单变量后验可直接从含该变量的最小团边缘化得到。
- **一致性硬要求**：对同一网络与同一证据，`ve` 与 `jt` 计算出的全部单变量后验边缘分布和 $P(E)$ 绝对误差必须 $< 10^{-12}$。
- **MPE**：采用 Max-Product 变量消元（对数域 `ln p`，`0.0` 映射为 $-\infty$）加精确回溯表，返回全局最优赋值 $\mathbf{x}^*$、$\ln P(\mathbf{x}^*)$、$P(\mathbf{x}^*)$ 与 $P(\mathbf{x}^* \mid E)$。
- **显式规模护栏**：当任一中间因子或团表项数超过默认上限（默认 `1,000,000` 表项，CLI 可配 `--max-table-size`）时，返回明确的 `TreewidthLimitExceeded` 错误而不发生内存溢出崩溃。

## 4. Native CLI 与退出码契约

- 子命令：
  - `validate <model.bif|json> [--json]`
  - `dsep <model> --x <vars> --y <vars> [--given <vars>] [--json]` / `dsep <model> --markov-blanket <var> [--json]`
  - `infer <model> [--query <vars>] [--evidence k=v,...] [--method jt|ve] [--json] [--out <file>]`
  - `mpe <model> [--evidence k=v,...] [--json] [--out <file>]`
  - `verify <model> --report <report.json> [--evidence k=v,...]`
- 退出码：
  - `0`：校验通过、`dsep` 判定条件独立（或 `--markov-blanket` 成功）、`infer`/`mpe` 成功或 `verify` 通过。
  - `1`：`dsep` 判定不独立（并输出激活路径见证）、证据严格零概率矛盾（`ImpossibleEvidence`）、树宽超限，或 `verify` 发现后验/MPE/路径与独立重算不符。
  - `2`：参数非法、`.bif`/JSON 语法错误、含环或 CPT 归一化失败、未知变量或状态、文件读写失败、同文件冲突或 stdout 断管（`SIGPIPE`）。

## 5. 验收项（冻结）

| 编号 | 用例与操作 | 通过条件 |
| --- | --- | --- |
| **R1** | 解析经典 5 节点 Pearl Burglary-Alarm `.bif`（`B, E -> A -> J, M`），分别用 `ve` 与 `jt` 计算 `P(B, E, A | J=T, M=T)`、解释消除 `P(B | A=T)` vs `P(B | A=T, E=T)` 及 `MPE(J=T, M=T)`。 | `P(J=T,M=T)=0.002084100239`、`P(B=T|J=T,M=T)=0.284171835364`、`P(E=T|J=T,M=T)=0.176066838405`、`P(A=T|J=T,M=T)=0.760692038863`、`P(B=T|A=T)=0.373551228282`、`P(B=T|A=T,E=T)=0.003268423588`；`MPE=(B=F,E=F,A=T,J=T,M=T)` 且 `joint=0.000628111260`；`ve` 与 `jt` 绝对误差均 `< 1e-12`。 |
| **R2** | 在 Burglary-Alarm 与经典 8 节点 Asia 网络上运行 `dsep` 与 `--markov-blanket`，覆盖链、分叉、对撞、对撞后代打开路径与多节点集合查询。 | `dsep(B,E|∅)=true`、`dsep(B,E|{A})=false`（见证 `B -> A <- E`）、`dsep(B,E|{J})=false`（对撞后代 `J` 打开 `B -> A <- E`）、`dsep(J,M|{A})=true`；`MB(A)={B,E,J,M}`、`MB(B)={A,E}`；全部激活路径通过独立逐跳校验。 |
| **R3** | 覆盖含环网络、自环、重复状态、未声明父节点、缺父组合、CPT 负值/超 1/行和偏离 $>10^{-6}$、零概率确定性矛盾证据（如 $P(X=0)=0$ 却观测 $X=0$）、不连通多分量网络、长链下溢防护（50 节点链网）与树宽护栏触发。 | 非法模型全部报准确错误类型并退出 `2`；矛盾证据返回 `ImpossibleEvidence`（退出 `1`，无 `NaN`）；50 节点长链对数缩放不发生下溢且 `ve`/`jt` 一致；篡改推理报告概率或 MPE 状态被 `verify` 退出 `1` 拒绝。 |
| **R4** | 团树结构不变量验证：对 Asia、Burglary、环状 4 节点钻石网与不连通森林网检验道德化、三角化极大团、运行交集性质（RIP）及全部单变量后验在团树不同含该变量的团中边缘一致。 | 所有测试网均满足运行交集性质，相邻团间消息收敛后同变量跨团边缘差 `< 1e-12`，三端序列化报告逐字节一致。 |
| **R5** | 200 组固定种子随机离散贝叶斯网络（4–10 节点、2–3 状态、含确定性 0/1 CPT 与多组随机证据），在 Native / JS / Wasm-GC 三端运行。 | 200/200 网络的 `ve`、`jt` 后验分布及 `P(E)` 与独立暴力联合分布枚举绝对误差均 `< 1e-12`；`mpe` 联合概率与暴力枚举精确匹配；随机 d-分离查询与独立暴力条件独立判定 / 路径验证 100% 一致；三端零警告全绿。 |
| **R6** | 使用 MIT 许可 Python `pgmpy` 编写 `scripts/oracle_bifnet.py`，对经典 `bnlearn` 标准 `.bif`（`burglary`、`asia`、`cancer`、`earthquake`、`sachs`、`child`、`alarm`）与 30 组随机较大网络（12–25 节点）做后验、MPE 与 d-分离外部对拍；另跑 4 组 CLI 样例与错误回归（含同文件保护、断管退出 `2`）。 | 全部标准网络及 30/30 随机网络后验误差 `< 1e-10`、MPE 概率一致、d-分离布尔结论 100% 一致；CLI 覆盖 `0/1/2` 退出码、原子落盘与断管诊断。 |

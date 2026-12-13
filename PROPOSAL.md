# bifnet 项目申报书

**基本信息**

- 项目名称：bifnet：离散贝叶斯网络（`.bif`）精确推理、d-分离证据链与团树校准引擎
- 参赛者：张恒瑞；GitHub ID：byhenryz
- 联系方式：2823253773@qq.com
- GitHub 仓库：https://github.com/byhenryz/bifnet
- 项目方向：AI 基础引擎 / 数据处理基础库；许可证：Apache-2.0
- 项目性质：基于经典概率图模型理论与 BIF 行业标准的 MoonBit 原创独立实现，非 `pgmpy` / `bnlearn` 移植

**项目简介与输出**

我希望解决的问题是：离散贝叶斯网络广泛用于医疗辅助诊断、工业设备根因定位与金融/安全风险推理，业界通行 `.bif`（Bayesian Interchange Format）模型格式；但在边缘端、静态工具链与浏览器 Wasm 环境中，缺乏零依赖、确定性且带可解释结构见证（如 d-分离激活路径）与独立核验机制的精确推理引擎。因此，我将 `bifnet` 定位为可复用的纯 MoonBit 贝叶斯网络解析、结构分析、精确推理与核验库及原生命令行工具。

项目输入为标准 `.bif` 或等价 JSON 贝叶斯网络模型及证据观测集（`Var=State`）。`validate` 校验语法、DAG 无环性与全部条件概率表（CPT）非负及行和为 1；`dsep` 用 Bayes-Ball 算法判定条件独立性 $X \perp Y \mid Z$，若不独立则输出最短具体**激活路径（active trail）见证**（标注每跳的链/分叉/对撞方向）并可查询任意节点的 Markov Blanket；`infer` 通过 Min-Fill 消元序执行变量消元（VE）或 Shafer-Shenoy 团树（Junction Tree）精确校准，输出目标变量后验分布与证据联合似然 $P(E)$；`mpe` 求解给定证据下的最可能全局赋值（Most Probable Explanation）；`verify` 独立校验活跃路径合法性、或在小网络上以暴力联合概率枚举独立复算后验与 MPE；退出码区分成功/条件独立成立（0）、不独立/零概率矛盾证据/核验失败（1）和语法/模型/I/O 错误（2）。

**核心功能与通用性**

- 我用纯 MoonBit 实现规范 `.bif` 词法语法解析器（支持 `network`、`variable`、`probability` 的 `table` 与条件父组合行、注释及浮点检查），严格拒绝环路、未声明父节点、重复状态名及行和偏离 $1$ 超过容差的 CPT。
- 我实现线性时间 **Bayes-Ball d-分离引擎**（带精确最短激活路径回溯与独立路径合法性检验）、**Min-Fill 启发式三角化**、**变量消元（VE）与 Shafer-Shenoy 团树消息传递**（支持对数域防下溢与多查询复用）以及 **Max-Product MPE 求解器**。
- 我提供仅依赖标准库的四个纯 MoonBit 核心包（`model`、`graph`、`infer`、`io`）和薄 Native CLI，支持 Native / JS / Wasm-GC 三端零警告编译、确定性平局规则、原子落盘与断管退出码 2。项目不处理连续高斯/混合网络、结构学习（从原始样本拟合 DAG）或 MCMC 近似采样，也不提供图形界面。

**三个完整的预期使用场景**

1. **经典诊断网络多查询精确推理（Burglary-Alarm / Asia）。** 工程师加载 `.bif` 医疗或告警诊断网络，输入观测证据 `JohnCalls=True, MaryCalls=True` 运行 `bifnet infer --method jt`，一次性经团树校准精确输出 `P(Burglary=True)=0.284172`、`P(Earthquake=True)=0.176067`、`P(Alarm=True)=0.760692` 及证据似然 `P(E)=0.002084`，同时运行 `bifnet mpe` 给出最可能联合状态解释。
2. **因果/条件独立性审查与“解释消除”路径见证。** 模型审计员运行 `bifnet dsep --x Burglary --y Earthquake --given JohnCalls` 检查对撞节点后代是否打开路径，工具返回 `independent=false` 并输出精确激活路径 `Burglary -> Alarm <- Earthquake`（附对撞后代激活说明），供人工或下游流程审阅。
3. **模型发布前合规校验与小网独立核验。** 团队在 CI 中执行 `bifnet validate model.bif` 拦截含环、缺行或 CPT 行和异常的网络定义；并通过 `bifnet verify` 对参考推理结果做独立联合概率或路径合法性复核，确保推理输出未被篡改或发生数值漂移。

**参考范围与验证计划**

我参考 Koller 与 Friedman《Probabilistic Graphical Models》中的 Bayes-Ball、Min-Fill 与 Shafer-Shenoy 团树经典方法，以 MIT 许可的 [`pgmpy`](https://github.com/pgmpy/pgmpy) 及 `bnlearn` 公开基准网络（`burglary`、`asia`、`cancer`、`earthquake`、`sachs`、`child`、`alarm`）作为外部独立对拍基线。上述算法为概率图领域公开方法，我不将其作为新算法宣称。

项目按 M0–M4 推进：M1 完成 `.bif`/JSON 解析与 DAG/CPT 强校验；M2 完成 Bayes-Ball d-分离、最短激活路径与 Markov Blanket；M3 完成变量消元、Shafer-Shenoy 团树、MPE 与 200 组小网络暴力联合分布穷举性质测试；M4 完成 Native CLI、4 组样例及 `scripts/oracle_bifnet.py` 30 组 `pgmpy` 对拍，通过三端零警告验证后开源发布。

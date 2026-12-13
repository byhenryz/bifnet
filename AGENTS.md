# bifnet Agent 协作规则（AGENTS.md）

## 1. 构建与测试命令

```bash
moon check --target native --deny-warn
moon test --target native --deny-warn
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
moon build --target native --deny-warn
python3 scripts/oracle_bifnet.py
```

## 2. 架构与编码硬约束（反屎山）

- 严格遵守 `TECH_DESIGN.md` 的 **4 核心包 + 1 薄 Native CLI** 划分：`src/model` / `src/graph` / `src/infer` / `src/io` / `src/cmd/main`。
- **零外部 Mooncakes 依赖**：仅使用 `moonbitlang/core`；`src/cmd/main` 声明 `supported_targets = "native"` 并使用极小 POSIX C 文件桩 `file_io.c`。
- **数值稳定与确定性**：消息传递与变量消元统一维护对数缩放因子防下溢；MPE 统一在对数域计算；拓扑序、Min-Fill 消元序、最短激活路径与 MPE 平局均采用固定字典序规则，确保三端字节一致。
- **先写测试再写实现**：围绕 `PRD.md` R1–R6 编写高信号测试。

## 3. 双对话分权与三闸门交接规则

- **独立 Git 仓库**：本目录单独 `git init -b main` 并对接 `https://github.com/byhenryz/bifnet`。
- **严格读写分权**：
  - **策划验收对话（Antigravity）**：只写 `PROPOSAL.md`、`PRD.md`、`REVIEW.md`；对 `src/`、`scripts/`、`examples/` 严格只读。
  - **实现落地对话（Codex 优先）**：写 `src/`、`scripts/`、`examples/`、`TECH_DESIGN.md`、`ROADMAP.md`、`README.md`、`moon.mod.json`；严禁修改 `PRD.md`、`PROPOSAL.md`、`REVIEW.md`。
- **三闸门**：`Gate 0`（已通过）→ `Gate 1`（M3 交卷审查）→ `Gate 2`（M4 CLI + `pgmpy` 对拍终验放行）。

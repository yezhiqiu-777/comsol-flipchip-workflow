# comsol-flipchip-workflow

[![Skill](https://img.shields.io/badge/Agent_Skill-comsol--simulation-blue)](skills/comsol-simulation/SKILL.md)
[![Baseline](https://img.shields.io/badge/Baseline-P3_Current-green)](#)
[![Dependencies](https://img.shields.io/badge/Runtime-Node.js_Core_+_PowerShell-orange)](#environment-requirements)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

面向 **COMSOL Multiphysics** 的工程化仿真与证据核验 Agent Skill（当前为 **P3 现行稳定版**，已完成全量通用配置脱敏），重点覆盖半导体先进封装 / 倒装芯片（Flip-Chip）热机械多物理场仿真、Model-as-Code 自动化驱动、独立证据预检门禁（L0）与防求解器作弊审查。

---

## 核心特性

- **Model-as-Code 驱动规范**：默认基于 **COMSOL LiveLink for MATLAB**（亦提供 Python `MPh` 备选规范），强制命名选择（Named Selections）绑定几何/材料/边界，禁止脆弱的硬编码实体编号。
- **6 级仿真状态阶梯（L0–L5）与维度升级门禁**：从概念建模、2D 截面、3D 局部/全象限到网格收敛与物理复核，明确每级证据要求与通过门槛。
- **零外部依赖证据预检门禁（P0 / P3）**：
  - `scripts/preflight.ps1` + `scripts/check_evidence.mjs`：基于原生 Node.js 核心模块校对 `manifest.sha256`、冻结阈值策略、命名选择绑定、网格质量与负雅可比、求解器原生残差终止日志和进程清理回执。
  - `scripts/mainline_verify.mjs`：向主线返回 `≤ 2048` 字符的结构化短 JSON 回执，原始证据留在磁盘供独立只读审查者直接复核。
  - `scripts/verify_flipchip3d.ps1`：针对 3D 倒装芯片条带与阵列工况的补充核验脚本。
- **可复现 2D 倒装芯片模板（P1）**：内置 `templates/flipchip-2d-thermal/` 完整端到端模板，涵盖参数化准备、隔离启动、独立核验及基于已保存解的显式后处理通道（`post/`）。
- **模块化领域参考文档**：按物理场拆分（先进封装、结构热应力、电磁、CFD/传质、声学/压电），按需加载以降低上下文开销。

---

## 仓库目录结构

```text
comsol-flipchip-workflow/
├── README.md                                  # 项目首页与使用说明
├── LICENSE                                    # MIT 开源协议
├── .gitignore                                 # 忽略 .mph / .mat / .bin / 本地运行与缓存目录
├── .env.example                               # 通用环境变量配置模板
└── skills/
    └── comsol-simulation/
        ├── SKILL.md                           # 技能主入口与核心规范
        ├── README.md                          # 技能模块布局简介
        ├── references/
        │   ├── drivers/                       # MATLAB LiveLink（默认）与 Python MPh 驱动规范
        │   ├── physics/                       # 5 个领域物理场参考模块
        │   ├── convergence-playbook.md        # 非线性/强耦合分步收敛排错指南
        │   ├── evidence-and-checks.md         # 统一轻量证据包与指标口径
        │   ├── mainline-verification.md       # 主线短回执核验说明
        │   ├── p0.md / p1-ab.md / p1-c-post.md # 门禁、模板与显式后处理规范
        │   ├── phase-handoff.md               # 分阶段交班契约
        │   └── review-checklist.md            # 独立只读审查红线清单
        ├── scripts/
        │   ├── preflight.ps1                  # 通用 L0 预检入口
        │   ├── check_evidence.mjs             # 核心零依赖证据校验器
        │   ├── mainline_verify.mjs            # 主线短回执调度与核验入口
        │   ├── verify_flipchip3d.ps1          # 3D 倒装芯片补充核验
        │   ├── inspect_model.m                # COMSOL 模型结构自检（MATLAB）
        │   ├── summarize_log.mjs              # 控制台日志轻量摘要
        │   ├── lookup_kb.mjs                  # 本地 COMSOL API 知识库检索
        │   └── preview.py / preview_png.ps1   # 结果图像预览辅助
        └── templates/
            └── flipchip-2d-thermal/           # 2D 倒装芯片热机械模板与显式后处理套件
```

---

## 环境要求

- **COMSOL Multiphysics**（含 LiveLink for MATLAB 模块，已在 6.4 验证）
- **MATLAB**（批处理 `-batch` 模式）
- **Node.js** `>= 20`（零第三方 npm 依赖，仅用原生核心模块）
- **Windows PowerShell 5.1**（L0 预检与 MATLAB 批处理调度）及 **PowerShell 7 (`pwsh`)**（3D 补充核验与 2D 模板验证）

---

## 快速开始

### 1. 安装技能到本地 Agent 环境

将 `skills/comsol-simulation/` 复制到你的 Agent 技能目录，例如：

```powershell
# Codex / 通用 .agents 目录示例
Copy-Item -Recurse .\skills\comsol-simulation "$HOME\.agents\skills\comsol-simulation"
```

### 2. 配置本地环境变量（通用脱敏配置）

参考 [`.env.example`](.env.example)，在当前终端会话中设置你的本机安装路径（避免将私有机路径写入源码）：

```powershell
$env:COMSOL_HOME       = "D:\path\to\COMSOL\Multiphysics"
$env:MATLAB_EXE        = "D:\path\to\MATLAB\bin\matlab.exe"
$env:COMSOL_CACHE_ROOT = "D:\comsol_cache"

# 2D 模板（templates/flipchip-2d-thermal）使用以下变量：
$env:P1_COMSOL_ROOT    = $env:COMSOL_HOME
$env:P1_MATLAB_EXE     = $env:MATLAB_EXE
$env:P1_WORK_DRIVE     = "D"   # 可选，默认允许非系统盘 D-Z
```

### 3. 运行 2D 倒装芯片模板示例

```powershell
# 1) 在独立空目录准备算例
node .\skills\comsol-simulation\templates\flipchip-2d-thermal\prepare.mjs `
  .\skills\comsol-simulation\templates\flipchip-2d-thermal\cases\baseline.json `
  D:\work\fc2d_baseline

# 2) 启动求解与证据导出（读取上一步输出的 tag 与 policy sha256）
node .\skills\comsol-simulation\templates\flipchip-2d-thermal\launch.mjs `
  D:\work\fc2d_baseline <RUN_TAG> <POLICY_SHA256>

# 3) 独立核验产物
node .\skills\comsol-simulation\templates\flipchip-2d-thermal\verify.mjs `
  D:\work\fc2d_baseline <RUN_TAG> <POLICY_SHA256>
```

### 4. 运行通用 L0 证据预检

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File .\skills\comsol-simulation\scripts\preflight.ps1 `
  -Project D:\work\my_project `
  -FrozenSHA256 <POLICY_SHA256> `
  -RunTag <RUN_TAG> `
  -ReceiptSHA256 <RECEIPT_SHA256>
```

---

## 安全与使用边界

- 本仓库所有脚本与参考文档均已剥离个人用户名与私有本地路径，仅包含通用环境变量与占位路径。
- 自动化 L0/脚本核验**不能替代**独立物理审查与工程判断；仿真报告中的数值、网格收敛与边界条件须经独立只读复核后方可用于正式结论。
- 禁止向 Git 仓库提交大型二进制求解文件（`.mph`、`.mat`、`*.bin`）与个人运行日志，已在 `.gitignore` 中默认排除。

## License

MIT License — 详见 [LICENSE](LICENSE)。

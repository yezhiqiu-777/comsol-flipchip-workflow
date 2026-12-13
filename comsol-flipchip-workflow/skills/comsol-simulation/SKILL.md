---
name: comsol-simulation
description: Use when building, automating, debugging, verifying, or reviewing COMSOL Multiphysics simulations via LiveLink for MATLAB (default) or Python (MPh), across semiconductor advanced packaging, structural-thermal, electromagnetics, CFD/mass transport, and acoustics/piezoelectricity. Enforces Model-as-Code, named selections, dimension escalation, unified evidence bundles, anti-solver-cheating review, and structured convergence debugging. Pair with mainline-workflow for multi-stage projects.
---

# COMSOL 多物理场仿真规范

**P0 最高准则 · 精度与验收优先。** 只优化工具往返和传入上下文的副本。未经用户明确批准，不得简化既定几何、材料本构、物理耦合、网格、单元阶次、时间步、求解容差、试验设计、验收阈值或审查范围。禁止跳过失败工况、复用未经核验的解、修改证据或越级。资源冲突时报告并暂停。下文最小模型仅适用于新课题探索。

## P1-A / P1-B · 阶段交接与厚度参数化

阶段结束或长会话需要交接时，按 [阶段交接](references/phase-handoff.md) 维护一页 HANDOFF.md，续接先查证据和现场。保持原审查与实验纪律。

参数化建模须执行 [八条护栏与模板操作](references/p1-ab.md)。仅合成二维倒装芯片单独变更基板厚度且匹配全部范围时可选 [已回测模板](templates/flipchip-2d-thermal/specs/case.md)。新目录全量重算，完成原 P0 和独立回归检查再派审。程序回归、数值验证、物理校核单列，禁止自动复用旧解或降低物理保真度。

## P1-C · 显式后处理续跑

全量求解是默认入口。仅重新导出受信的 Flip-Chip 细网格解时，按 [后处理续跑](references/p1-c-post.md) 显式指定 post。校验冻结输入、上游代码、运行版本、检查点和原始证据。厚度、材料、网格或求解设置有变即重新求解。续跑另记导出回执，保持原审查要求。

## P0 执行与派发

- **主线收包默认只取结构化核验结果**。Worker 完工并释放写权限后，按 [短回执操作](references/mainline-verification.md) 运行受信本地脚本。匹配的 FC16 和三维条带用 `scripts/mainline_verify.mjs` 一次编排下列门禁。原件完整落盘，正常不预读或回显整批回执、脚本、清单与日志，异常按路径和字段取片段。其他协议保留各自完整门禁。只有完成全部必检项才可派审，独立审查直接读原件。

- 对冻结规格为 `flipchip_3d_smoke/pack01` 的三维条带，主线必须在通用、项目专项两道 L0 后按 [三维补充检查](references/p0.md#三维条带补充检查) 运行 `scripts/verify_flipchip3d.ps1`。任一失败或未测都暂停派审，保留原定独立审查。其他模板不套用条带专用字段。

- 主线保留完整路线图和流程。Worker 默认只接当前包任务、冻结要求、相关证据路径、一份驱动与主物理场。耦合接口、验证、异常和安全所需材料按需补读。原有审查节点、独立性与实验纪律全部保留。
- 回传通常不超过 300 字，复杂包 500 字内，列状态、失败、关键数值与单位、风险、报告和证据路径。完整报告落盘，影响判断的异常不得截断。按需查 [预检与预览操作](references/p0.md)，不要遍历整个经验库或无关文档。
- 主线在每次正式派审前独立运行 [preflight.ps1](scripts/preflight.ps1)，按冻结阈值核对原始证据与进程回执。失败或不可验证直接退回 Worker，不唤醒审查模型。通过后仍做原定审查。禁止依据 Worker 的 PASS、自报退出码或自报等级放行。
- 合并连续命令，长算例使用有界长等待、进程完成通知或低频检查。禁止高频空轮询和全文打印大日志。正常只在计划卡前查一次额度。相同错误连续 3 次或约 15–20 次工具调用仍无有效进展时，保存诊断并上报，不能中断仍在正常求解的任务。
- 模型按宿主实际能力选择。Gemini 默认 Neon，轻量任务用 Hydrogen，不默认使用 Carbon。GPT 默认 Sol，仅极难问题用 Astra。联网搜索优先 Hydrogen，只提供可公开内容。常规脚本与窄审查 medium，整理 low，疑难排错与高风险 L5/L6 按需 high。不以节省推理替代必要验证。未配置的模型不得假称已调用。

本技能管“COMSOL 里怎么建、怎么算、怎么验、怎么查”，推进节奏与派发审查交给 `mainline-workflow`。开始前先读 `~/.agents/_shared-memory/preferences.md（或环境变量 `COMSOL_HOME` / `MATLAB_EXE`）` 获取默认驱动与本机绝对路径（不硬编码路径）。

## 六条铁律

1. **脚本为唯一真源（Model-as-Code）**：优先用代码生成、求解与导出模型；`.mph` 是运行产物而非可 diff 源码。若在 GUI 中微调，保存前必须执行 `Compact History`，再导出 `.m`（或 `.java`）与文本/HTML 模型报告并同步回 `src/`。
2. **禁止裸几何实体编号**：绝不把脆弱的 `selection.set([12, 15])` 写死在参数化模型里。统一使用 `Explicit` 命名选择、`Box` / `Cylinder` / `Ball` 坐标盒选择、`Adjacent`、`Difference` 或 `Cumulative Selection`，并在证据包里导出 `selections_audit.txt` 复核。
3. **最小保真度起步与复杂度升级**：选择能**保留目标物理现象的最小模型**起步，禁止一上来就堆叠全尺寸、全耦合、非线性大模型或大批量扫描。
   - **几何尺度**：当对称性成立且不会抹掉目标效应时，优先 `2D / 轴对称 / 单胞` → `3D 最小对称单元` → `局部子模型 / 全尺寸`；当关注偏置芯片、非对称叠层、封装角部微凸点或非均匀阵列等**破缺对称效应**时，允许直接从**简化粗网格 3D 模型**起步。无论是否采用对称/降维，都必须在 `ROADMAP.md` 与 `choices_delta.md` 中写一句**采用或放弃对称性的物理依据**。
   - **物理复杂度**：按 `单物理场线性` → `单向耦合` → `双向/非线性强耦合` → `参数化扫描` 逐级通过烟雾测试后放开。
4. **单位与参考态显式化**：所有参数必须带 COMSOL 显式单位 `[um]`、`[GPa]`、`[W/(m*K)]`、`[degC]`（温差注意 `[K]` 与 `[degC]` 区别）；显式声明零应力/固化参考温度 `T_ref`、参考压力、温变材料有效区间与外推行为。
5. **严禁“为求收敛偷偷改物理”**：未经主线记录并获用户确认，禁止通过大幅放宽相对容差（如默认 `1e-3` 放到 `0.1`）、私加人工阻尼/弱弹簧/虚假热容、截断载荷步或篡改材料参数来制造“已收敛”假象。任何求解器或数值稳定项调整必须写入本轮“新引入的选择”。
6. **大产物与缓存隔离在非系统盘**：仿真项目、`runs/<pack_id>/` 中的 `.mph`、`-tmpdir` 与 `-recoverydir` 均指向偏好文件或环境变量指定的非系统盘数据路径（避免写入系统盘）；隔离实验只复制 `src/` 与轻量配置，**绝不整仓复制 `runs/`**。批处理结束必须清理自启的 `comsolmphserver` / 后台进程，避免占死内存与许可证。

## 仿真诚实状态阶梯（覆盖通用阶梯）

汇报与 `ROADMAP.md` 中必须如实标注到**有硬证据支撑的最高一级**，不可跳级：

1. `脚本已生成`：建模/求解/导出代码已落盘，尚未在 COMSOL 中运行。
2. `几何/网格无报错`：几何构建完成、命名选择非空且经检查；`mesh_stats.json` 中 `inverted_check_status == "measured"` 且 `inverted_count == 0`（无法读取记 `unmeasured`，不可自动视作无反转单元）。
3. `求解器已收敛`：退出码为 0、载荷/参数步完整走到目标值、日志残差与容差满足原定要求（无未授权放宽）。
4. `数值已验证`：通过网格/时间步（或特征尺度）敏感性检查，且关键守恒量（热通量、支反力、质量/电流/功率）误差达标。
5. `物理已校核`：与外部物理基准完成定量对账；**必须附子分级标签与 4 项必填要素**，避免把量级估算混同于实测验证：
   - 子分级：`5a 解析/量纲估算`（验方向与量级）｜`5b 公开案例/文献复现`（验建模方法）｜`5c 同工况实测对比`（验当前器件定量预测偏差）。
   - 必填要素：`对照对象`、`工况匹配程度`、`定量偏差`、`支持哪条结论`（明确外推边界）。
6. `可入论文/报告`：图表、口径、单位、参数表与最终 `src/` + `evidence/` 哈希完全一致并通过独立审查。

## 推荐仿真项目目录结构

```text
<D 盘课题根目录>/
├── ROADMAP.md                # 主线唯一状态源（来自 mainline-workflow）
├── .gitignore                # 忽略 runs/、*.mph、*.mph.recovery、*.mphbin、临时文件
├── specs/                    # 【执行会话只读】原始任务书、文献材料参数表、解析/实验基准
├── src/                      # 【唯一真源】建模、求解、证据导出与后处理脚本
├── runs/<pack_id>/           # .mph 与原始求解大文件（按包隔离，不进 Git）
├── evidence/<pack_id>/       # 轻量文本/JSON/CSV/PNG 证据包 + manifest.sha256（进 Git）
└── reports/                  # 调研简报、执行报告、独立审查报告、空转报告
```

## 标准拆包链（按课题裁剪，按交付阶段提交分级证据）

每包仅要求交付**对应目标阶段**的必需证据（见 [references/evidence-and-checks.md](references/evidence-and-checks.md) 第 0 节），早期规格包与几何包不要求求解日志。

1. **包 1 · 规格与参数对账**：调研并冻结 `specs/`（几何尺寸、温变材料表、参考态、边界口径、基准解与目标误差）。
2. **包 2 · 几何与选择集**：参数化建模 + 命名选择 + `selections_audit.txt` + 几何/分组截图。
3. **包 3 · 烟雾算例**：降维/粗网格 + 单物理场线性跑通，打通自动 `evidence/` 导出链路。
4. **包 4 · 完整物理场与非线性耦合**：按阶梯开启耦合、本构与接触，保持 `T_ref` 与容差受控。
5. **包 5 · 数值验证与物理校核**：网格/时间步敏感性（避开奇异点）、守恒量校核、解析或文献对比。
6. **包 6 · 参数化扫描 / 数据集生成**：小样本试跑验证耗时与磁盘增长，再执行批量跑批并流式回收 `.mph` 内存。
7. **包 7 · 后处理与终稿对账**：出图、汇总表格、与 `evidence/` 数值交叉核对并执行跨工具独立审查。

## 按需参考文档索引（只读当前包需要的）

### 1. 驱动方式（起手选定 1 种写入 `ROADMAP.md`，同一包内不混写）
- **LiveLink for MATLAB（默认）**：[references/drivers/matlab-livelink.md](references/drivers/matlab-livelink.md)
- **Python (`MPh`)（备选：大规模批扫 / 衔接代理模型）**：[references/drivers/python-mph.md](references/drivers/python-mph.md)

### 2. 物理场模块（按课题勾选，可叠加）
- **半导体先进封装多物理场**（TSV/微凸点/晶圆翘曲/RVE/粘塑性/IMC 界面）：[references/physics/packaging-multiphysics.md](references/physics/packaging-multiphysics.md)
- **通用固体力学、传热与热应力**：[references/physics/structural-thermal.md](references/physics/structural-thermal.md)
- **电磁场**（AC/DC、RF/波动光学、焦耳/感应加热）：[references/physics/electromagnetics.md](references/physics/electromagnetics.md)
- **流体与传质**（层流/湍流、共轭传热、两相流、稀物质/电化学）：[references/physics/cfd-mass-transport.md](references/physics/cfd-mass-transport.md)
- **声学与压电 / MEMS**：[references/physics/acoustics-piezo.md](references/physics/acoustics-piezo.md)

### 3. 验收、审查与收敛排错
- **统一证据包契约与导出骨架**：[references/evidence-and-checks.md](references/evidence-and-checks.md)
- **独立只读审查清单（含防求解器作弊）**：[references/review-checklist.md](references/review-checklist.md)
- **非线性/强耦合收敛排错阶梯**：[references/convergence-playbook.md](references/convergence-playbook.md)

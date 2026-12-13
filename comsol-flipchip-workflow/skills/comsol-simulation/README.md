# comsol-simulation

COMSOL Multiphysics 工程化仿真领域技能，默认与 `mainline-workflow` 叠加使用：
- `mainline-workflow` 负责路线图、调研门禁、分包派发、独立审查与空转熔断；
- `comsol-simulation` 负责 Model-as-Code 规范、驱动约定（默认 LiveLink for MATLAB，可选 Python `MPh`）、多物理场口径、自动证据包、防求解器作弊审查与收敛排错。

## 文件布局

- `SKILL.md`：通用核心铁律、6 级仿真状态阶梯、维度升级门禁、标准目录与按需索引。
- `references/drivers/matlab-livelink.md`：LiveLink for MATLAB 驱动规范（默认）。
- `references/drivers/python-mph.md`：Python `MPh` 驱动规范（备选）。
- `references/physics/`：按需加载的物理场模块（仅读取当前课题涉及的模块）：
  - `packaging-multiphysics.md`（半导体先进封装多物理场）
  - `structural-thermal.md`（通用结构力学、传热与热应力）
  - `electromagnetics.md`（AC/DC、RF/光学、焦耳/感应加热）
  - `cfd-mass-transport.md`（层流/湍流、共轭传热、两相流、传质/电化学）
  - `acoustics-piezo.md`（压力/热粘性声学、压电/MEMS）
- `references/evidence-and-checks.md`：统一轻量证据包格式与导出骨架。
- `references/review-checklist.md`：独立只读审查红线清单。
- `references/convergence-playbook.md`：非线性/强耦合分步收敛排错阶梯。

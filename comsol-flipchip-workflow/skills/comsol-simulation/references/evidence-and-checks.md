# 统一证据包契约与前置硬核检查

**P0 补充**：检查前读 [独立预检契约](p0.md)。原分级要求是下限。启动器在进程结束后写独立回执，主线核对运行号和受信摘要。导出脚本不能预填成功退出码或等级。L0 只决定是否可派审，绝不直接授予等级。

无论驱动选择 **LiveLink for MATLAB** 还是 **Python (`MPh`)**，所有证据文件均使用**完全一致的文件名、字段名、类型与单位**存放在 `evidence/<pack_id>/`（轻量化，可直接进 Git，供只读独立审查与跨工具复审）。

## 0. 按交付类型/目标阶段的分级必交矩阵

**按本包目标阶段决定必交证据**，未进入的阶段在 `meta.json` / 报告中标 `N/A（本包未达此阶段）`——既不让早期包被求解日志规则卡死，也禁止缺失后续证据却越级宣称状态：

| 包类型 / 目标状态 | 必需交付 | 暂不要求（标 `N/A`） |
|---|---|---|
| **规格 / 调研包**（前置基线） | `meta.json`、冻结 `specs/`（参数、单位、`T_ref`、来源与可信度、待确认项）、调研简报（`reports/`）、`manifest.sha256` | `selections_audit.txt`、`mesh_stats.json`、`solver.log`、`balance_check.json` |
| **L1 · 纯脚本包** | `meta.json`、`src/` 脚本、`choices_delta.md`、`manifest.sha256` | 网格、求解与守恒输出 |
| **L2 · 几何 / 选择集 / 网格包** | `meta.json`、`params_materials.csv`、`selections_audit.txt`、几何/选择集 `figures/*.png`、`choices_delta.md`、`manifest.sha256`；若本包包含网格生成，**必交** `mesh_stats.json` 与网格图 | `solver.log`、`balance_check.json` |
| **L3 · 求解 / 耦合包** | L2 全部 + 完整 `solver.log` + `balance_check.json`（至少含退出码/续延步目标到达值与关键观测量）+ 场量/收敛图 | 网格无关性与外部基准对账 |
| **L4 · 数值验证包** | L3 全部 + 网格/时间步（或截断域）敏感性表/图 + `balance_check.json` 守恒误差达标 | 外部物理基准对账 |
| **L5–L6 · 物理校核 / 终稿包** | L4 全部 + 校核对账记录（含 `5a/5b/5c` 子分级、`对照对象`、`工况匹配程度`、`定量偏差`、`支持哪条结论`；焊点寿命另含循环序号、取值区域与寿命模型） | — |
| **批扫 / 数据集包（附加）** | 除对应等级证据外，必交 `failed_samples.csv`（零失败时保留表头并在 `meta.json` 记 `failed_count: 0`） | 单样本完整 `.mph`（按抽检策略留存） |

## 1. 标准目录清单与关键 Schema

```text
evidence/<pack_id>/
├── meta.json               # pack_id、日期、驱动、COMSOL/MATLAB或Python版本、git commit、脚本路径、mph路径与大小、wall_time_s、exit_code（未求解为 null）、target_stage、claimed_stage
├── solver.log              # 完整求解/批处理日志原文（L3+ 必交，禁止手抄摘要替代）
├── mesh_stats.json         # 网格统计与反转单元检测结果（含网格的 L2+ 必交，字段见下表）
├── params_materials.csv    # 列头统一：name,expression,value_num,unit,description；另附 T_ref 与温变材料在 [T_min, T_max] 端值抽检（L2+ 必交）
├── selections_audit.txt    # 每个命名选择与物理场/边界特征实际绑定的维度与实体 ID 列表（L2+ 必交）
├── balance_check.json      # 守恒量、关键工程观测量、续延/载荷步实际到达参数值、误差与 pass/fail（L3+ 必交）
├── choices_delta.md        # 本轮“新引入的选择”（含采用或放弃对称性的依据、口径、材料、网格、容差、稳定项），无改动写“无”（L1+ 必交）
├── figures/                # 关键静态 PNG（带清晰色标与单位）
└── manifest.sha256         # 本包证据文件与涉及 src/ 脚本的 SHA-256 清单（所有包必交；大 .mph 记于 meta.json 或里程碑包）
```

### 后续启动器的运行证据

每个运行号使用一份冻结快照，包含源码、全部工况参数和外部输入，并记录 SHA-256 指纹。该运行号下的所有工况从同一快照读取。证据先写入本轮独立目录，主线按运行号和清单通过 L0 后才归档。进程释放后，仅清理当次成功工况独占的 `tmp/`，保留失败诊断。

分别记录 `solve_status` 与 `export_status`。求解状态依据原始运行回执和完整已保存解，导出状态依据本次导出回执及产物，失败时记录各自的失败环节。只有完整且可重开的已保存解、原始运行回执、上游指纹和验收所需输入均能核对且一致，才可使用适用范围内已验证的后处理入口。源文件、模型输入或验收阈值变化时走原完整流程。

### 三维默认交付与计时

三维结构求解包默认交付三维变形图与 von Mises 应力云图。变形图注明变形放大倍数和位移单位，应力云图色标注明应力单位。尖角和理想粘结界面端部按潜在奇异区处理，单点峰值不作收敛或失效判据。

过程预览宽度为 800–1024 px，同时保留全分辨率原图。出图失败时，已有可信保存解且满足上述核验条件的工况可通过已验证入口单独补导，另记导出回执。

`meta.json` 分开记录整轮 `total_wall_time_s` 和按工况记录的 `per_case_wall_time_s`，单位为秒。对两种口径分别说明是否包含启动和清理。

### `mesh_stats.json` 跨驱动统一 Schema（MATLAB / Python 严格一致）

| 字段名 | JSON 类型 | 单位 / 枚举 | 缺失或无法读取时的合法值 |
|---|---|---|---|
| `mesh_tag` | `string` | 如 `"mesh1"` | 必填，不可省略 |
| `num_elem` | `integer \| null` | 个（1） | `null` |
| `dof` | `integer \| null` | 个（1）；未组装解时为 `null` | `null` |
| `quality_measure` | `string` | 如 `"skewness"` / `"unmeasured"` | `"unmeasured"` |
| `min_quality` | `number \| null` | 无量纲 `[0, 1]` | `null` |
| `mean_quality` | `number \| null` | 无量纲 `[0, 1]` | `null` |
| `inverted_check_status` | `string` | `"measured"` \| `"unmeasured"` | `"unmeasured"` |
| `inverted_count` | `integer \| null` | 个（1） | `null`（**严禁写 `0`、`false` 或 `-1`**） |
| `inverted_check_reason` | `string` | `measured` 时为 `""`；`unmeasured` 时说明原因 | 必填非空说明 |

## 2. 主线前置硬核门槛（核不过直接退回，不进审查）

> 仅校验**第 0 节中对应本包目标阶段的必需项**；其余项记录为 `N/A`。

| 检查项 | 适用阶段 | 最低通过条件 |
|---|---|---|
| 文件完整性与清单 | 全部 | 当前阶段必需文件均存在且非空，`manifest.sha256` 校验通过 |
| 冻结区保护 | 全部 | `specs/` 与冻结参考基准未被改动（规格包本身经用户确认后冻结） |
| 对称性与新选择披露 | L1+ | `choices_delta.md` 完整记录本轮新增假设、容差与对称性取舍依据 |
| 几何与选择集 | L2+ | `selections_audit.txt` 中无意外空选择（`entities = []`） |
| 网格有效性 | 含网格的 L2+ | `mesh_stats.json` 字段与 Schema 一致；**`inverted_check_status == "measured"` 且 `inverted_count == 0`**（`unmeasured` 不得自动放行，须修复查询脚本或在 COMSOL 中人工核查并留痕）；`min_quality < 0.01` 时附局部位置说明 |
| 求解完成度 | L3+ | `exit_code == 0`；`solver.log` 真实包含收敛终止记录；载荷/辅助扫描完整到达目标值（如 `lambda = 1.0`） |
| 守恒量与敏感性 | L4+ | 对应物理场守恒误差与敏感性偏差在 `specs/` 约定阈值内 |
| 物理校核要素 | L5+ | 已标明 `5a / 5b / 5c`，且 `对照对象`、`工况匹配程度`、`定量偏差`、`支持哪条结论` 四项齐全 |
| 状态诚实度 | 全部 | `meta.json` 中的 `claimed_stage` 不超过已有证据支持的最高阶梯 |
| 环境卫生 | L2+ | 无残留自启 `comsolmphserver` / `comsolbatch` 进程；未向 C 盘写入新的 `.mph` 或缓存大文件 |

## 3. 最小导出骨架（双驱动同 Schema）

### MATLAB (`export_evidence.m` 关键片段)
```matlab
% 1. 网格统计（MATLAB jsonencode 默认 ConvertInfAndNaN=true，将 NaN 序列化为 JSON null）
meshTag = 'mesh1';
st = mphmeshstats(model, meshTag);
numElem = NaN; minQ = NaN; meanQ = NaN; dofVal = NaN;
qMeasure = "unmeasured";
invStatus = "unmeasured";
invCount = NaN;
invReason = "";

if isfield(st, 'numelem'), numElem = double(st.numelem); end
if isfield(st, 'minquality'), minQ = double(st.minquality); end
if isfield(st, 'meanquality'), meanQ = double(st.meanquality); end
if isfield(st, 'qualitymeasure'), qMeasure = string(st.qualitymeasure); end

if isfield(st, 'numinverted') && ~isempty(st.numinverted)
    invStatus = "measured";
    invCount = double(st.numinverted);
else
    invReason = "mphmeshstats did not return field 'numinverted'; inspect model.mesh(tag).stat() or GUI warnings.";
end

meshInfo = struct( ...
    'mesh_tag', string(meshTag), ...
    'num_elem', numElem, ...
    'dof', dofVal, ...
    'quality_measure', qMeasure, ...
    'min_quality', minQ, ...
    'mean_quality', meanQ, ...
    'inverted_check_status', invStatus, ...
    'inverted_count', invCount, ...
    'inverted_check_reason', invReason ...
);
writelines(jsonencode(meshInfo, 'PrettyPrint', true), fullfile(evDir, 'mesh_stats.json'));

% 2. 参数导出（与 Python 统一列头：name,expression,value_num,unit,description）
pNames = cell(model.param.varnames());
nP = numel(pNames);
T = table(strings(nP,1), strings(nP,1), strings(nP,1), strings(nP,1), strings(nP,1), ...
    'VariableNames', {'name','expression','value_num','unit','description'});
for k = 1:nP
    nm = pNames{k};
    T.name(k) = string(nm);
    T.expression(k) = string(model.param.get(nm));
    try, T.value_num(k) = string(model.param.evaluate(nm)); catch, T.value_num(k) = "unmeasured"; end
    try, T.unit(k) = string(model.param.evaluateUnit(nm)); catch, T.unit(k) = "unmeasured"; end
    T.description(k) = string(model.param.descr(nm));
end
writetable(T, fullfile(evDir, 'params_materials.csv'));

% 3. 命名选择审计
fid = fopen(fullfile(evDir, 'selections_audit.txt'), 'w');
selTags = cell(model.selection.tags());
for k = 1:numel(selTags)
    tag = selTags{k};
    ents = model.selection(tag).entities();
    fprintf(fid, '%s | label=%s | count=%d | entities=%s\n', ...
        tag, char(model.selection(tag).label()), numel(ents), mat2str(double(ents(:)).'));
end
fclose(fid);
```

### Python (`export_evidence.py` 关键片段)
```python
import json, csv
from pathlib import Path

jm = model.java
ev_dir = Path(cfg.evidence_dir)
ev_dir.mkdir(parents=True, exist_ok=True)

# 1. 网格统计（与 MATLAB 严格同字段、同类型；无法查询写 unmeasured + null）
mesh_tag = "mesh1"
stat = jm.mesh(mesh_tag).stat()
inv_status = "unmeasured"
inv_count = None
inv_reason = ""
try:
    inv_count = int(stat.getNumElem("inverted"))
    inv_status = "measured"
except Exception as exc:
    inv_reason = f"stat.getNumElem('inverted') unavailable: {exc}"

def _safe_num(fn, cast):
    try:
        return cast(fn())
    except Exception:
        return None

mesh_info = {
    "mesh_tag": mesh_tag,
    "num_elem": _safe_num(stat.getNumElem, int),
    "dof": None,  # 组装求解后由对应 soltag 填入整数，未组装保持 null
    "quality_measure": str(stat.getQualityMeasure()) if hasattr(stat, "getQualityMeasure") else "unmeasured",
    "min_quality": _safe_num(stat.getMinQuality, float),
    "mean_quality": _safe_num(stat.getMeanQuality, float),
    "inverted_check_status": inv_status,
    "inverted_count": inv_count,
    "inverted_check_reason": inv_reason,
}
(ev_dir / "mesh_stats.json").write_text(json.dumps(mesh_info, indent=2, ensure_ascii=False), encoding="utf-8")

# 2. 参数导出（与 MATLAB 统一列头：name,expression,value_num,unit,description）
with (ev_dir / "params_materials.csv").open("w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["name", "expression", "value_num", "unit", "description"])
    for nm in list(jm.param().varnames()):
        name = str(nm)
        expr = str(jm.param().get(nm))
        try:
            val = str(jm.param().evaluate(nm))
        except Exception:
            val = "unmeasured"
        try:
            unit = str(jm.param().evaluateUnit(nm))
        except Exception:
            unit = "unmeasured"
        w.writerow([name, expr, val, unit, str(jm.param().descr(nm))])

# 3. 命名选择审计
lines = []
for tag in list(jm.selection().tags()):
    sel = jm.selection(tag)
    ents = list(sel.entities())
    lines.append(f"{tag} | label={sel.label()} | count={len(ents)} | entities={ents}")
(ev_dir / "selections_audit.txt").write_text("\n".join(lines), encoding="utf-8")
```
> 提示：在 COMSOL 6.4 首次试跑若 `mphmeshstats` 或 `stat` 接口签名有细微差异（例如 `inverted_check_status` 落成 `unmeasured`），通过检查 `fieldnames(st)` / `stat.getClass().getMethods()` 修正为真实查询方式；**绝不吞异常改写成 `0` 或 `false`**。

## 4. 双驱动启用顺序

- **先单驱动闭环，再扩第二驱动**：先用一个简单的烟雾模型，在默认驱动（`matlab-livelink`）上从建模、求解一直跑到证据导出与前置硬核全部通过，验证 COMSOL 6.4 的真实返回字段与单位。
- 后续确需启用备选驱动（`python-mph`）时，先用**同一个小模型**跑通并逐项比对两端生成的 `mesh_stats.json` 与 `params_materials.csv`（字段名、类型、单位与数值均一致），再投入正式课题。

### 生成 `manifest.sha256`（Windows PowerShell 5.1）
```powershell
$root = $env:PROJECT_ROOT  # e.g. D:\work\my_comsol_project
$targets = @(Get-ChildItem "$root\src" -Recurse -File) + @(Get-ChildItem "$root\evidence\pack01" -Recurse -File | Where-Object { $_.Name -ne 'manifest.sha256' })
$targets | Sort-Object FullName | ForEach-Object {
  $h = (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower()
  $rel = $_.FullName.Substring($root.Length + 1).Replace('\', '/')
  "$h  $rel"
} | Set-Content "$root\evidence\pack01\manifest.sha256" -Encoding UTF8
```

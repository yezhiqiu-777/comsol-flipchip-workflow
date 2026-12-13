# P1-C · 只重跑后处理

新工况默认按 [P1-B](p1-ab.md) 完整求解。Flip-Chip 模板提供显式 post 模式用于重新导出已保存的细网格主冷却解。当前支持厚度模板的 161 点位移 CSV 导出，可改位移单位与有效数字。求解、重划网格、继续载荷步、补跑失败工况和变更验收规则均走完整流程。

## 准入

- 从上一轮主线交接中取独立记录的 source run tag、规范哈希、执行回执哈希和证据清单哈希。清单哈希另作 --trusted-manifest 参数，从已验证的交接记录提供。勿从待验证清单现场计算并作为授权。
- 用当前模板 prepare.mjs 和目标 JSON 生成全新的未求解目录。保留这次 prepare 返回的 policy。后处理启动前逐字节比较源和目标的全部 src/、specs/、实际工况、冻结配置和阈值。厚度、材料、网格及求解脚本改动会被拒绝，包括重新冻结后的改动。源运行也须通过现有 P0 与 P1-B 证据校验。
- 只有 post/export.example.json 所示的导出字段可以变。displacement_unit 支持 m、um、nm，significant_digits 为 15–17。原 export_evidence.m 同时生成物理验收证据，仍纳入指纹。不能用这一路径修改该脚本或运行自定义 MATLAB 代码。
- 保持原 MATLAB 与 COMSOL 安装位置，实际版本必须与源运行一致。使用已知有效且可重开的 MPH，保留粗网格与零载荷的原始证据。历史日志、回执、模型文件、工况或证据遇到缺失或校验冲突时拒绝复用。

## 运行

以可信技能目录下的 templates/flipchip-2d-thermal 为 $template。P1_COMSOL_ROOT 与 P1_MATLAB_EXE 沿用全量求解配置。把下列内容写到工作区中的计划文件，填写真实绝对路径与已记存的哈希。output 的父目录须存在，output 为新的 D 盘目录，与原始算例和目标输入目录分离，绝对路径不含空格或单引号。

~~~json
{
  "source": {
    "root": "D:/work/original_case",
    "tag": "<原始运行号>",
    "policy": "<原冻结规格的 SHA-256>",
    "receipt": "<原独立求解回执的 SHA-256>",
    "manifest": "<已记录的原证据清单 SHA-256>"
  },
  "target": {
    "root": "D:/work/prepared_case",
    "policy": "<目标 prepare 返回的 policy>"
  },
  "export_config": "D:/work/export.json",
  "output": "D:/work/post_output"
}
~~~

~~~powershell
# 可选，检查输入相容性及输出路径，既不创建目录也不启动 COMSOL
node "$template\post\post.mjs" --from post --trusted-manifest $trustedManifest --check $plan
if ($LASTEXITCODE -ne 0) { throw '先处理预检错误，暂停导出' }
# 重新导出，必须显式指定 post
node "$template\post\post.mjs" --from post --trusted-manifest $trustedManifest $plan
if ($LASTEXITCODE -ne 0) { throw '后处理未放行，保留诊断并核对原因' }
~~~

POST_OUTPUT_INVALID 表示计划的输出路径已被占用、父目录不存在或路径不符合规则。只需改为已有父目录下的全新合法目录再检查，禁止由此触发重算。`--check` 的 ELIGIBLE_FOR_POST 只覆盖输入和检查当时的输出路径，不保证写权限、许可证或运行环境。正式发布仍检查安装位置、运行版本并排他创建输出目录。

FULL_SOLVE_REQUIRED 表示拒绝当前复用申请。物理输入、网格、求解设置变化时使用新目录完整求解。若只是计划填写错误，先从可信原件纠正回执或导出配置。两种情况都不会静默启动求解。

## 产物与验收

后处理用临时副本重开原解，刷新 161 点位移，核对坐标、数值及三点弦高。原始 SI 数据保留 17 位有效数字，另输出指定单位的展示 CSV。粗网格与零载荷沿用原证据的摘要，并经原验收公式复核，不把它们标记为本轮新解。生成的 post_receipt.json 记录源路径、检查点 SHA-256、运行号、上游指纹、独立后处理进程与产物摘要。仅在源和目标复核、进程退出、导出全部成功后提交回执。缺少有效回执、哈希不符或目录中途失败时，禁止将其中的文件作为成功导出。

post 回执仅说明导出成功。它不替代求解回执，不继承旧审查通过状态，不提高源算例的验证等级。补入现有工作包时，由主线按原审查流程处理。

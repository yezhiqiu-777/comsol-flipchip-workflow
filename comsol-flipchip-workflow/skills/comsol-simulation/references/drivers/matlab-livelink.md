# 驱动规范：LiveLink for MATLAB（默认）

执行 [P0 预检与预览](../p0.md)。批处理必须保存完整日志，向会话只送 summarize_log.mjs 摘要和折叠选择集。真实退出码由外层启动器在进程结束后记录。API 失败先用 inspect_model(model) 查询实际标签，用 lookup_kb.mjs 精确检索，禁止反复盲猜。

## 适用场景

- 课题默认首选；尤其适合复用 COMSOL GUI 导出的 `.m` 脚本、使用官方 `mph*` 辅助函数（`mphmeshstats`、`mphgetselection`、`mphglobal`、`mphinterp`、`mphplot`）或对接既有 MATLAB 后处理代码。
- 本机绝对路径从 `~/.agents/_shared-memory/preferences.md` 读取，不要在 `src/` 里写死私有机路径（统一通过 `src/config_local.m` 或环境变量注入）。

## 脚本模块化拆分

不要把全部逻辑塞进一个几千行的 GUI 导出文件，统一拆成：
- `src/config_pack.m`：包 ID、路径（`comsol_bin`、`comsol_mli`、`tmpdir`、`recoverydir`、`run_dir`、`evidence_dir`）、端口与计算核数。
- `src/params_define.m`：几何、工艺与材料参数（全部带显式单位字符串，与 `specs/` 一一对应）。
- `src/build_model.m`：建模、命名选择、材料、物理场、网格，返回 `model` 对象。
- `src/solve_model.m`：求解器配置、批处理运行与日志落盘。
- `src/export_evidence.m`：按 `references/evidence-and-checks.md` 导出全套轻量证据文件与 PNG 图。
- `src/run_pack.m`：唯一入口，串联 `mphstart` → `build` → `solve` → `export_evidence` → `mphsave` → `onCleanup` 清理。

## 启动、连接与进程清理（Windows PowerShell 5.1）

1. **强制指定 D 盘临时与恢复目录**，避免写入 C 盘：
   ```powershell
   $serverExe = '$env:COMSOL_HOME\bin\win64\comsolmphserver.exe'
   $port = 2036
   $logFile = '$env:PROJECT_ROOT\evidence\pack01\solver.log'
   $proc = Start-Process -FilePath $serverExe -ArgumentList @(
     '-port', $port,
     '-silent',
     '-tmpdir', '$env:COMSOL_CACHE_ROOT\tmp',
     '-recoverydir', '$env:COMSOL_CACHE_ROOT\recoveries',
     '-autosave', 'off',
     '-logfile', $logFile
   ) -PassThru
   ```
   - 如需限制线程数，按核数追加 `'-np', '8'`。
   - 多作业并行时换用独立端口（如 `2037`、`2038`），禁止抢占已有端口。
   - 首次以无头方式启动 `comsolmphserver.exe` 时，若尚未设置 LiveLink 登录凭据，COMSOL 会提示初始化用户名/密码，此时交由用户在终端完成一次性初始化，**不要在脚本里硬编码明文密码**。

2. **无头运行 MATLAB 入口**（用 `try / catch / finally` 与 `onCleanup` 保证退出时断开并仅终止自己拉起的 server PID）：
   ```powershell
   try {
     & '$env:MATLAB_EXE' -batch "run('$env:PROJECT_ROOT\src\run_pack.m')"
     $matlabExit = $LASTEXITCODE
   } finally {
     if ($proc -and -not $proc.HasExited) { Stop-Process -Id $proc.Id -Force }
   }
   ```

3. **MATLAB 侧标准连接骨架**：
   ```matlab
   import com.comsol.model.*
   import com.comsol.model.util.*
   addpath(cfg.comsol_mli);
   mphstart(cfg.port);
   ModelUtil.showProgress(cfg.progress_log);
   cleanupObj = onCleanup(@() safe_disconnect(cfg.model_tag));
   model = ModelUtil.create(cfg.model_tag);
   ```
   其中 `safe_disconnect` 内执行 `try; ModelUtil.remove(tag); end` 和 `try; ModelUtil.disconnect; end`。

## 耗时大模型批处理切换（`comsolbatch`）

当模型已构建保存为 `runs/<pack_id>/input.mph` 且预计求解超过数十分钟时，优先释放 MATLAB 会话，改用 `comsolbatch.exe` 独立求解并写 `batchlog`：
```powershell
& '$env:COMSOL_HOME\bin\win64\comsolbatch.exe' `
  -inputfile '$env:PROJECT_ROOT\runs\pack04\input.mph' `
  -outputfile '$env:PROJECT_ROOT\runs\pack04\solved.mph' `
  -batchlog '$env:PROJECT_ROOT\evidence\pack04\solver.log' `
  -tmpdir '$env:COMSOL_CACHE_ROOT\tmp' `
  -recoverydir '$env:COMSOL_CACHE_ROOT\recoveries' `
  -autosave off
```
求解完成后再短暂连 MATLAB 跑 `export_evidence.m` 提取轻量结果与云图。

## GUI 导出 `.m` 文件的清洗清单

从 COMSOL GUI 导入已有模型时，必须完成：
1. 在 GUI 中先执行 **文件 → 压缩历史记录（Compact History）**，再另存为 **适用于 MATLAB 的模型文件（.m）**。
2. 删除残留的撤销步骤、硬编码绝对路径（如 `C:\Users\...\data.txt` 改为 `fullfile(cfg.specs_dir, ...)`）。
3. 把裸数字实体列表 `selection.set([...])` 替换为命名选择或坐标盒选择，并核对 `mphgetselection` 输出与 GUI 一致。
4. 显式调用 `mphmeshstats(model, 'mesh1')` 写入网格统计；批扫时在循环内仅保留紧凑表/MAT 文件，按 `cfg.save_mph` 控制是否落盘完整 `.mph`。

## 后续启动器规范

每个运行号使用一份冻结快照，包含源码、全部工况参数和外部输入，并记录 SHA-256 指纹。该运行号下的所有工况从同一快照读取。证据先写入本轮独立目录，主线按运行号和清单通过 L0 后才归档。进程释放后，仅清理当次成功工况独占的 `tmp/`，保留失败诊断。

分别记录 `solve_status` 与 `export_status`。求解状态依据原始运行回执和完整已保存解，导出状态依据本次导出回执及产物，失败时记录各自的失败环节。只有完整且可重开的已保存解、原始运行回执、上游指纹和验收所需输入均能核对且一致，才可使用适用范围内已验证的后处理入口。源文件、模型输入或验收阈值变化时走原完整流程。

2026-12-11 的三维倒装芯片粗网格冷却工况在 MATLAB 的 `finalize_raw_solver_log` 失败，发生在 `mphsave` 之前。离线 `summarize_log.mjs` 从原生日志读到 1 条残差行，`LinRes` 为 `4.3e-13`。该回归仅确认摘要器可读此日志。

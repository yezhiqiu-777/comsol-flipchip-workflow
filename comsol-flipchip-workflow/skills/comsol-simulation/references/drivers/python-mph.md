# 驱动规范：Python (`MPh`)（备选）

执行 [P0 预检与预览](../p0.md)。批处理必须保存完整日志，向会话只送 summarize_log.mjs 摘要和折叠选择集。独立启动器在进程结束后记录真实 Python 退出码、超时与服务清理状态。

## 适用场景

- 大规模参数化扫描、自动化采样（LHS / Sobol）、直接衔接 PyTorch / scikit-learn / SciPy 构建代理模型或优化闭环。
- 启用前先在起手计划卡注明切换原因，并确认 `preferences.md` 中登记了**真实 Python 解释器路径**（避开 WindowsApps 空占位符）且已安装 `mph` 与匹配位数的 Java 运行支持（由 COMSOL 自带 JVM 提供）。

## 环境与缓存约定

1. **启用顺序门禁**：先在默认驱动（`matlab-livelink`）上用一个烟雾小模型完整走通“建模 → 求解 → 证据导出 → 硬核验收”，再启用 `python-mph`，并用同一小模型交叉核对两端产出的 `mesh_stats.json` 与 `params_materials.csv` 字段名、类型与单位完全一致。
2. 首次使用该驱动的包先跑一条前置自检：确认 `python -c "import mph; print(mph.__version__)"` 成功且能定位 COMSOL 6.4 安装目录。
3. 磁盘缓存保护：
   - 仅使用经核实的 `mph.option(...)` 配置项，不臆造未支持的参数名；
   - 启动 Python 子进程前将进程级 `TEMP`、`TMP` 指向 `$env:COMSOL_CACHE_ROOT\tmp`，并在需要长时间重型求解时将构建好的 `.mph` 交由 `comsolbatch.exe -tmpdir $env:COMSOL_CACHE_ROOT\tmp -recoverydir $env:COMSOL_CACHE_ROOT\recoveries -autosave off -batchlog ...` 执行，以确保临时文件与恢复文件 100% 落盘 D 盘。

## 模块化拆分

- `src/config_pack.py`：路径、预算、核数与开关配置（不硬编码私钥或跨机私路径）。
- `src/build_model.py`：使用 `mph` 上层接口配合底层 Java API（`jmodel = model.java`）建模。凡是 `MPh` 未直接封装的复杂物理场、命名选择、求解器序列与 `StudyFeature`，一律直接操作 `model.java`（语法与 COMSOL Java API / MATLAB LiveLink 同源）。
- `src/solve_model.py`：执行求解（轻量烟雾直接 `model.solve(study_name)`，重型求解转 `comsolbatch.exe` 捕获完整 `solver.log`）。
- `src/export_evidence.py`：按 `references/evidence-and-checks.md` 导出完全相同文件名与字段的证据包。
- `src/run_pack.py`：统一 CLI 入口，非零异常时确保退出码非零并记录错误栈。

## 内存与批扫卫生

- `MPh` 通过 JPype 托管 JVM，**单个 Python 进程内同一时刻避免反复 `mph.start()`**；启动一次 `client = mph.start(cores=cfg.cores)` 复用。
- 参数化扫描循环内：
  - 每次修改参数优先复用同一模型实例并清除旧解（或每 N 组后 `client.remove(model)` / 周期性重启子进程释放堆内存）；
  - 仅落盘紧凑数值阵列（`.npz` / `.csv` / `.parquet`）和抽样抽检图，**不要为成百上千组样本逐一保存含完整网格解的 `.mph`**；
  - 记录失败样本的参数行与错误码到 `evidence/<pack_id>/failed_samples.csv`，禁止静默跳过并伪造“100% 完成”。
- 复核 COMSOL 底层 API 细节时，可在 GUI 中 `Compact History` 后另存 `.java` 文件对照翻译，不要凭记忆猜 feature tag 或属性键名。

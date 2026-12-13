# P1-A / P1-B · 单工况模板与交接

[通用交接方式](phase-handoff.md)适用于所有阶段。主线把不随工况变化的要求放在派发文本前部，当前工况和错误放末尾。无任务切换时不强制切换模型或会话。

## 八条护栏

1. **输入隔离**。仅允许声明的独立参数进入工况。派生量统一计算，阈值在已核对的规格内冻结。拒绝未知字段、重复键、隐式单位、越界和多级继承。
2. **逐工况审计**。回读尺寸、坐标、材料及物理节点覆盖、夹持位置和实际长度、网格选择和解工况。非空不足以证明绑对。
3. **范围声明**。先读对应模板的 specs/case.md。匹配维度、几何拓扑、材料、界面、载荷、求解器和目标量，列出禁用条件。
4. **保真优先**。不能为了套模板丢失非线性、温变、黏塑性、热传导、界面损伤或三维效应。范围不符须独立选型建模。
5. **全量重算**。每个新工况使用新目录、唯一运行号、新建模型和网格、全部求解、独立回执。相同工况仅重新导出时，可以按 [P1-C](p1-c-post.md) 显式复核并重开已有解。
6. **分列结论**。程序回归、数值验证、物理校核和独立审查分别报告。两档估计不能自动升为 L4，不能把历史结果、图像或程序通过当成实测。
7. **网格复核**。每次重做网格检查和两档敏感性。极端值检查薄层、局部网格、测点与奇异点。拓扑、最小特征、材料或目标量变更须重新设计验证，不套用本基准。
8. **保留审查**。继续执行所有原审查节点与已要求的跨厂商独立只读审查。主线先核对安装版本与冻结摘要，跑原 P0，再跑模板回归。任意失败拒绝派审和发布，补证或更正后新目录重跑。已通过机械检查也不能免审。

## 已回测的二维模板

[flipchip-2d-thermal](../templates/flipchip-2d-thermal/specs/case.md) 适用于原 13 域倒装芯片小变形平面应力模型，单独改变基板厚度。仅回测 0.4 与 0.6 mm 两端，中间值仍须完整验收。不能外推寿命、分层、三维翘曲。原材料、层厚、焊点、热载荷与网格是固定输入，除 H 外禁止用覆盖配置更改。0.4 mm 对旧版 161 点和网格回归，变厚工况按独立物理位置和原两档判据验收。模型标签、图、积分分层与测点随 H 更新。原始结果 d76f8f2f 仅作为数值回归参考，未采用其自报等级。

### 单工况操作

下例在已验证的 Windows、Node 24、COMSOL 6.4.293、中文求解日志和 MATLAB R2026a 下使用。以 P0 的绝对技能目录为 $skill，并从 preferences.md 取本机 $comsolRoot、$matlabExe。使用 D 盘已存在父目录下全新无空格无单引号的 $out。主线独占启动、受信摘要和回执。每步先核对上一步成功，不能从 Worker 副本重新计算期望摘要。主线需留存 prepare 的 tag、policy 和 launch 的 receipt，不能只依赖项目中的副本。

~~~powershell
$t = Join-Path $skill 'templates\flipchip-2d-thermal'
$env:P1_COMSOL_ROOT = $comsolRoot
$env:P1_MATLAB_EXE = $matlabExe
$inputFile = Join-Path $t 'cases\baseline.json'
$ticket = node "$t\prepare.mjs" $inputFile $out | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw '输入或冻结失败' }
$lines = node "$t\launch.mjs" $out $ticket.tag $ticket.policy
if ($LASTEXITCODE -ne 0) { throw '保留失败目录并检查 reports/console.log' }
$receipt = ($lines[-1] | ConvertFrom-Json).receipt
$trustedEntryHash = 'B43B0044A26AF53AAA2D5C455C1B2220161DFE6055F357B1334CF5862CA313E5'
if ((Get-FileHash "$skill\scripts\preflight.ps1").Hash -ne $trustedEntryHash) { throw '预检入口变化' }
& pwsh.exe -NoProfile -File "$skill\scripts\preflight.ps1" -Project $out -FrozenSHA256 $ticket.policy -RunTag $ticket.tag -ReceiptSHA256 $receipt
if ($LASTEXITCODE -ne 0) { throw 'L0 未通过' }
$report = node "$t\verify.mjs" $out $ticket.tag $ticket.policy $receipt
if ($LASTEXITCODE -ne 0) { throw '回归未通过' }
$report | Set-Content -Encoding UTF8 "$out\reports\regression.json"
~~~

0.6 mm 使用 cases/substrate_06mm.json。新工况另存到课题目录，按相同结构指定 extends 为 baseline.json、唯一 case_id 和 geometry.substrate_thickness，例如 0.5[mm]。不允许覆盖已安装模板。模型哈希仅校验本轮文件，绝不把旧 .mph 当新工况输入。回归还读取已保存模型的物理配置，核对平面应力、二次位移单元、1 m 面外厚度绑定和载荷。COMSOL 保存格式变化时需重新验证该读回流程。

主线在 ROADMAP.md 记下 case_id、tag、RAN_TWO_GRID_ESTIMATE、审查结果、异常和下一步，然后运行下列命令。交接检查会复核清单、输入、受信回执、基准和路线图，失败须重新核对。create 禁止覆盖已有交接页，更新时先归档旧版。

~~~powershell
node "$t\handoff.mjs" create $out $ticket.tag $ticket.policy $receipt
node "$t\handoff.mjs" check  $out $ticket.tag $ticket.policy $receipt
~~~

若升级 P0 或日志格式改变导致校验失败，重新验证并发布匹配版本。不得为使检查通过而临时替换哈希或放宽判据。

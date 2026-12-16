# 小狼毫 Weasel + 雾凇拼音（rime-ice）Windows 10 安装指南（修订版）

> 修订说明（相对原版）：
>
> - 第 1 步：补充 64 位系统 `SysWOW64` 残留、注册表残留的清理与排障。
> - 第 4 步："退出算法服务"增加任务管理器兜底做法（不同版本菜单措辞不一）。
> - 第 9 步：plum 措辞改为"本流程不采用"，不再暗示 plum 本身不可靠。
> - 版本锚点：稳定线 0.17.x（当前 0.17.4）、雾凇 full.zip（滚动更新）标注为参考值。

> 执行者须知：
>
> - 严格按步骤顺序执行，每一步做完必须做"验收检查"，验收不通过不许进入下一步。
> - 禁止在部署成功之前修改任何 YAML 皮肤、配色、快捷键、词库开关。
> - 禁止使用 PowerShell 5.1 的 Get-Content / Set-Content 读写任何含中文的 YAML 文件（会把 UTF-8 写坏成 GBK）。要读写一律用：
>
>   `[IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)` 和 `[IO.File]::WriteAllText($p, $t, (New-Object Text.UTF8Encoding($false)))`
> - 禁止删除 `rime_ice.userdb/`（个人词频库，删了不可逆）。
> - 一旦某步连续失败 2 次，停下来汇报，不要继续打补丁。

---

## 0. 术语对齐（先读，避免走错层）

- **小狼毫 Weasel** = Windows 上的 Rime 前端程序（EXE 安装包）
- **雾凇拼音 rime-ice** = 一套 YAML 配置 + 词库 + Lua + opencc 的**配置包**，不是软件
- **用户文件夹** = `%APPDATA%\Rime`，放配置、词库、build 缓存、用户词典
- **build/** = 部署时生成的机读缓存，删了会自动重建，是排障常用手段

三者关系：装小狼毫 → 把雾凇配置铺进用户文件夹 → 点"重新部署"编译 build → F4 选雾凇。

---

## 1. 环境清理（推倒重来，不要修旧的）

1. 任务管理器（Ctrl+Shift+Esc）结束所有 `WeaselServer.exe`、`WeaselDeployer.exe` 进程。
   - 若输入法导致资源管理器崩溃：在任务管理器"文件 → 运行新任务"里输入 `explorer.exe` 恢复。
2. 控制面板 / 设置 → 应用 → 卸载"小狼毫输入法"。
3. 手动删除以下残留（存在才删）：
   - `C:\Users\<用户名>\AppData\Roaming\Rime`（先整体复制到桌面 `Rime备份-<日期>` 留档，**确认复制成功后再删**）
   - `C:\Program Files\Rime`
   - `C:\Program Files (x86)\Rime`
   - `C:\Windows\System32\weasel.dll`、`C:\Windows\System32\weasel.ime`（旧版本升级残留的常见崩溃源）
   - **64 位系统额外检查** `C:\Windows\SysWOW64\weasel.dll`、`C:\Windows\SysWOW64\weasel.ime`（存在才删；32 位组件在 64 位系统可能落在这里，只清 System32 会漏）
4. **验收**：`Test-Path "$env:APPDATA\Rime"` 返回 `False`；`Get-Process WeaselServer -EA SilentlyContinue` 无输出。

> **进阶排障（可选，仅在清理后仍异常/崩溃时做）**：小狼毫在注册表中可能残留 CLSID 项指向已删除的 `weasel.dll`（如 `HKLM\SOFTWARE\Classes\CLSID\{A3F4CDED-B1E9-41EE-9CA6-7B4D0DE6CB0A}` 及 `HKLM\SOFTWARE\Microsoft\CTF\TIP\` 下相关项）。确认是残留后再删，改注册表前先导出备份。**普通全新安装无需动注册表。**

---

## 2. 安装小狼毫（只装程序，不配任何东西）

1. 下载**稳定版**安装包（不要用 Nightly / CI 的 "latest"）：
   <https://github.com/rime/weasel/releases>
   文件名形如 `weasel-0.17.x-installer.exe`，取最新 0.17.x（参考：稳定线为 0.17.x，如 0.17.4；Releases 页里的 "latest" 是测试构建，别下错）。
2. 双击安装，**路径保持默认**，安装语言选"中文（中国大陆）"。
3. 装完**不要重启、不要改任何配置**。
4. **验收**：托盘出现"中"字图标；开始菜单 → 小狼毫输入法 → 能看到"用户文件夹""程序文件夹""重新部署"三项。
5. 点一次"用户文件夹"，确认打开的是 `C:\Users\<用户名>\AppData\Roaming\Rime`（目录此时基本是空的，只有 installation.yaml / user.yaml）。

> 若打开的用户文件夹不是这个路径（0.17.3 起有已知 bug：默认路径为空时会跳到"此电脑"）：去 `C:\Program Files\Rime\` 运行 `WeaselSetup.exe`，把用户文件夹显式设为上述绝对路径，再重试。**不要用相对路径**。`%APPDATA%\Rime` 必须是绝对路径。

---

## 3. 下载雾凇完整包

1. 打开 <https://github.com/iDvel/rime-ice> → Releases → 下载最新版 **`full.zip`**（约 15MB，**不是** Source code zip，**不是**只含词库的更新包；版本滚动更新，以 Releases 页最新版为准）。
2. 下载慢可换仓库 README 里给的镜像。
3. 解压到一个临时目录，例如 `D:\rime-ice-full\`。
4. **验收**：解压出来的根目录下能直接看到这些文件/文件夹：
   - `rime_ice.schema.yaml`
   - `default.yaml`
   - `weasel.yaml`
   - `cn_dicts\`、`en_dicts\`、`lua\`、`opencc\`
   ❌ 如果看到的是 `full\rime_ice.schema.yaml`（多套了一层 `full` 目录），说明解错层了，重新解压到根。

---

## 4. 铺配置（关键步骤，最容易出错）

1. 托盘"中" → **退出算法服务**（先停服务再动文件）。
   - 不同版本菜单措辞可能不一致（有的版本没有"退出算法服务"这一项）。若找不到，直接用任务管理器结束 `WeaselServer.exe`、`WeaselDeployer.exe` 即可，效果相同。
2. 打开 `%APPDATA%\Rime`，**除 `installation.yaml` 和 `user.yaml` 外全部删掉**（这两个是程序自己写的，保留）。
   - 注：`user.yaml` 会保存当前方案、中英状态等。保留它是为了避免丢配置；若铺完后 F4 仍找不到雾凇，走第 6 步分支 C。
3. 把第 3 步解压目录里的**全部内容**（不是外层文件夹本身）复制进 `%APPDATA%\Rime` 根目录。
4. **验收（务必逐个核对）**：
   - `Test-Path "$env:APPDATA\Rime\rime_ice.schema.yaml"` → `True`
   - `Test-Path "$env:APPDATA\Rime\cn_dicts"` → `True`
   - `Test-Path "$env:APPDATA\Rime\lua"` → `True`
   - ❌ 不允许出现 `$env:APPDATA\Rime\full\rime_ice.schema.yaml` 这种嵌套

---

## 5. 首次部署

1. 托盘"中" → **重新部署**。
2. 首次编译词库较慢，图标可能显示"维护中"，耐心等 1–3 分钟。
3. **验收**：
   - `%APPDATA%\Rime\build\` 目录重新生成，里面有 `rime_ice.schema.yaml`、`weasel.yaml` 等编译产物
   - 托盘图标恢复"中"
   - 日志目录 `%TEMP%\rime.weasel\*.log` 里搜 `Error parsing` **无输出**

### 分支 A：部署卡住 / 一直"维护中" / 图标不恢复

1. 任务管理器结束 `WeaselServer.exe` 和 `WeaselDeployer.exe`
2. 删除 `%APPDATA%\Rime\build`
3. 双击 `C:\Program Files\Rime\WeaselServer.exe` 重新拉起服务
4. 托盘再点"重新部署"
5. 仍失败 → 看 `%TEMP%\rime.weasel\` 最新 log，把报错原文贴出来汇报，**不要自行改 YAML**

### 分支 B：log 里出现 `Error parsing YAML ... end of map not found`

说明某个 YAML 被写坏成 GBK 了。定位到报错文件，用 UTF-8 无 BOM 重新写回：

```powershell
$p = "$env:APPDATA\Rime\出问题的文件.yaml"
$t = [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)
[IO.File]::WriteAllText($p, $t, (New-Object Text.UTF8Encoding($false)))
```

改完回到分支 A 重部署。

---

## 6. 启用雾凇方案

1. 切到小狼毫输入状态，按 **F4**（或 \`Ctrl+\`\`）呼出方案选单。
2. 勾选 **雾凇拼音**，确认。
3. **验收**：在任意输入框打 `zhongguo`，候选出现"中国/祖国/中过…"等中文词；左 Shift 能切中英。

### 分支 C：F4 里找不到"雾凇拼音"

打开 `%APPDATA%\Rime\default.custom.yaml`（用 VSCode 或记事本另存为 UTF-8），确认/加入：

```yaml
patch:
  schema_list:
    - schema: rime_ice
```

**注意**：如果文件里已经有 `patch:`，把 `schema_list` 合并进同一个 `patch` 下，不要写第二个 `patch:`。

保存为 **UTF-8 无 BOM**，回分支 A 重部署。

---

## 7. 收尾（部署成功后才允许做）

以下都是可选美化，**部署没成功之前一步都不要碰**：

- 每页 9 个候选：`default.custom.yaml` 的 `patch` 下加 `menu/page_size: 9`
- 皮肤/字号/横排：新建或编辑 `weasel.custom.yaml`
- 编程软件默认英文：在 `weasel.custom.yaml` 的 `patch/app_options/` 下加

```yaml
Code.exe:
  ascii_mode: true
WindowsTerminal.exe:
  ascii_mode: true
powershell.exe:
  ascii_mode: true
pwsh.exe:
  ascii_mode: true
cmd.exe:
  ascii_mode: true
```

每改一次都要重新部署。

改完统一走：退出算法服务（或任务管理器结束 WeaselServer.exe / WeaselDeployer.exe）→ 删 build → 重新拉 WeaselServer → 重新部署。

---

## 8. 最终验收清单（全部打勾才算完成）

- [ ] `%APPDATA%\Rime\rime_ice.schema.yaml` 存在于根目录，无 `full\` 嵌套
- [ ] `build\` 目录成功生成，log 无 `Error parsing`
- [ ] F4 能选到"雾凇拼音"
- [ ] 打 `zhongguo` 出中文候选
- [ ] 左 Shift 中英切换正常
- [ ] 重启一次 Windows 后输入法仍正常（验证服务自启）
- [ ] `rime_ice.userdb/` 未被删除
- [ ] 桌面 `Rime备份-<日期>` 保留完好

---

## 9. 硬性禁止清单（违反即回滚到第 1 步）

1. 本流程**不采用** plum / rime-install 方式安装（plum 是 rime-ice 官方维护的安装方式之一；这里不采用，是因为 Windows 下需额外 git/bash 环境且网络不稳易中断，并非 plum 本身不可靠）
2. 禁止用 PowerShell 默认编码读写中文 YAML
3. 禁止把 `full` 外层文件夹整个拷进 Rime 目录
4. 禁止删除 `rime_ice.userdb`、`installation.yaml`、`user.yaml`
5. 禁止在部署成功前修改皮肤、配色、快捷键
6. 禁止安装 Nightly / CI 构建版（Releases 页 "latest" 标签）小狼毫
7. 同一分支失败 2 次必须停下汇报，不许继续试错

---

## 10. 完成记录

本次任务大功告成！

# 小狼毫(Rime)+雾凇 配置备份到 GitHub 私有仓库 · AI 执行手册

> 用途：让 AI 按本文件逐步执行，把 Rime 配置安全备份到 GitHub 私有仓库；换电脑/重装时一键恢复。  
> 适用：Windows + 小狼毫(Weasel) + 雾凇拼音(rime-ice)。  
> 版本：1.0（已核验，含一键恢复脚本）  
> 核验要点：用户目录优先级、不备份清单、部署命令均已对照 Rime 官方资料核对无误。

---

## 0. 给 AI 的启动约定

执行本文件时，你必须遵守：

1. **逐阶段执行**，每个阶段结束向用户汇报「做了什么 / 结果如何」，再进入下一阶段。
2. **只读探测优先**：任何写入、删除、push 之前，先做只读检查并把结果展示给用户。
3. **遇到第 10 节列出的情形，立即停止并询问用户**，不得自行猜测继续。
4. **绝不执行** `git push --force`、`git reset --hard`、对 Rime 用户目录做 `Remove-Item -Recurse`。
5. 所有命令在 **PowerShell** 中执行；若终端中文乱码，先执行 `chcp 65001`。
6. 涉及浏览器授权、输入密码/Token 的步骤，**必须交由用户本人操作**，AI 只负责给出指引。

---

## 1. 目标与非目标

### 目标

- 把 Rime **配置类文件**备份到 GitHub **私有仓库**（Private），充当异地网盘。
- 保证恢复时能「拉下来 + 重新部署」即满血复活。
- 提供一键恢复脚本，换电脑时无需重复踩坑。

### 非目标

- ❌ 不备份打字记录、用户词频（`.userdb`）。
- ❌ 不备份可自动重建的编译产物（`build/`、`*.bin`、`trash/`）。
- ❌ 不做多设备实时同步（那是 Rime 自带 `sync_dir` 的职责）。
- ❌ 不改动用户现有的输入方案、词库内容。

---

## 2. 不可违反的铁律

| #  | 铁律                                                     | 原因                 |
| -- | ------------------------------------------------------ | ------------------ |
| R1 | 仓库必须是 **Private**                                      | 配置里可能含个人习惯、专有名词    |
| R2 | **绝不提交** `*.userdb/`、`sync/`、`build/`、`trash/`、`*.bin` | 隐私 + 体积 + 跨机冲突     |
| R3 | 首次 push 前必须用 `git ls-files` 人工核对清单                     | 最后一道防翻车闸门          |
| R4 | 不在 Rime 目录内做任何「清理」「重置」类操作                              | 用户多日心血，误删即灾难       |
| R5 | 备份成功后再谈优化，顺序不可颠倒                                       | 先保命，再美化            |
| R6 | 恢复时必须先杀 WeaselServer 再覆盖文件                             | 否则文件占用/数据库写入导致覆盖失败 |

---

## 3. 阶段 A：定位真实的 Rime 用户目录

⚠️ **不要假设路径就是 `%AppData%\Rime`**，用户可能在小狼毫安装时改过「用户文件夹」。

### A1. 查注册表（权威来源）

```powershell
$reg = Get-ItemProperty -Path 'HKCU:\Software\Rime\Weasel' -ErrorAction SilentlyContinue
$reg.RimeUserDir
```

- 有返回值 → 那就是真实用户目录，记为 `$RIME`。
- 返回空 → 用默认值：

```powershell
$RIME = Join-Path $env:APPDATA 'Rime'
```

> 官方优先级：先读注册表 `HKCU\Software\Rime\Weasel\RimeUserDir`，读取失败才回退 `%APPDATA%\Rime`。

### A2. 验证目录有效

```powershell
Test-Path $RIME
Get-ChildItem $RIME | Select-Object Mode, LastWriteTime, Name | Format-Table -AutoSize
```

**判定标准**：应能看到 `*.custom.yaml`、`*.schema.yaml`、`cn_dicts/`、`build/` 等。若为空或不存在 → 停止，让用户在小狼毫托盘右键「用户文件夹」里确认实际位置。

### A3. 检查是否已是 Git 仓库

```powershell
Test-Path (Join-Path $RIME '.git')
```

- `True` → **停止**，告知用户该目录已受版本控制（可能是 plum 方案管理器留下的），需人工确认后再决定是否复用，切勿贸然覆盖。
- `False` → 继续。

---

## 4. 阶段 B：环境检查

```powershell
git --version
gh --version          # 可选，没有也不影响
```

### 分支处理

| 情况               | 处理                                                               |
| ---------------- | ---------------------------------------------------------------- |
| `git` 未安装        | 引导用户装 Git for Windows（<https://git-scm.com/download/win），装完重开终端> |
| `git` 已装、`gh` 未装 | 走 **HTTPS + 凭据管理器** 路线（见 6.B）                                    |
| 两者都有             | 优先走 **gh CLI** 路线（最省事）                                           |

### 顺带确认身份配置

```powershell
git config --global user.name
git config --global user.email
```

任一为空 → 让用户提供，然后：

```powershell
git config --global user.name  "用户提供的名字"
git config --global user.email "用户提供的邮箱"
```

### 关闭行尾自动转换（减少 diff 噪音）

```powershell
git config --global core.autocrlf false
```

---

## 5. 阶段 C：写入 `.gitignore`（核心防线）

在 `$RIME` 下创建 `.gitignore`，内容**原样照抄**（已含 `trash/`）：

```gitignore
# ============================================
# Rime 配置备份 .gitignore
# 原则：只备份「配置」，不备份「打字记录」
# ============================================

# --- 编译产物：可自动重建，体积大 ---
build/
trash/
*.bin
*.prism.bin
*.table.bin
*.reverse.bin
*.gram.bin

# --- 用户数据：含隐私，绝不入库 ---
*.userdb/
*.userdb
userdb/
sync/
installation.yaml
user.yaml

# --- 日志与临时文件 ---
*.log
*.tmp
*.bak

# --- 系统杂项 ---
.DS_Store
Thumbs.db
desktop.ini
```

写入命令（PowerShell）：

```powershell
$gitignore = @'
build/
trash/
*.bin
*.prism.bin
*.table.bin
*.reverse.bin
*.gram.bin
*.userdb/
*.userdb
userdb/
sync/
installation.yaml
user.yaml
*.log
*.tmp
*.bak
.DS_Store
Thumbs.db
desktop.ini
'@
Set-Content -Path (Join-Path $RIME '.gitignore') -Value $gitignore -Encoding UTF8
```

### ⚠️ 隐私自查（必须让用户亲自看一眼）

以下文件**属于配置、会被备份**，但可能夹带个人信息，需用户确认是否接受：

| 文件                    | 可能含什么          |
| --------------------- | -------------- |
| `custom_phrase.txt`   | 自造短语、邮箱、地址、手机号 |
| `*.custom.yaml`       | 自定义快捷键、个人偏好    |
| `default.custom.yaml` | 方案列表、标点设置      |

若用户不希望其中某项上云 → 追加到 `.gitignore` 即可，不影响整体备份。

---

## 6. 阶段 D：初始化并首次提交

```powershell
Set-Location $RIME
git init
git branch -M main
git add .
```

### 🛑 强制闸门：人工核对文件清单

```powershell
git ls-files
```

**AI 必须把这份清单完整展示给用户，并逐条确认：**

- [ ] 清单里**没有**任何 `*.userdb`、`userdb/`、`sync/`、`build/`、`trash/`、`*.bin`
- [ ] 清单里**有** `*.custom.yaml`、`*.schema.yaml`、`cn_dicts/` 等配置
- [ ] 用户认可 `custom_phrase.txt` 等内容可上云

**任何一项不满足 → 停止，回到阶段 C 修正 `.gitignore`，然后：**

```powershell
git rm -r --cached .
git add .
```

核对通过后才允许提交：

```powershell
git commit -m "backup: 小狼毫+雾凇 配置初始备份"
```

---

## 7. 阶段 E：创建私有仓库并推送

### 路线一：gh CLI（推荐，最不易错）

```powershell
gh auth status
```

- 未登录 → 让用户执行 `gh auth login`，选择 `GitHub.com` → `HTTPS` → 浏览器授权。**此步必须用户本人操作。**
- 已登录 → 继续：

```powershell
gh repo create rime-config-backup --private --source=. --remote=origin --push
```

一条命令同时完成「建私有仓库 + 绑 remote + 推送」。

### 路线二：HTTPS + 凭据管理器（无 gh 时）

1. 让用户在浏览器打开 <https://github.com/new>
2. **必须勾选 `Private`**，仓库名建议 `rime-config-backup`
3. **不要**勾选「Add a README / .gitignore / license」（否则首次 push 会冲突）
4. 创建后回到终端：

```powershell
git remote add origin https://github.com/<用户名>/rime-config-backup.git
git push -u origin main
```

1. 弹出登录窗口时，**由用户本人完成浏览器授权**（Git Credential Manager 自动处理，无需手输密码）。

> ⚠️ 若用户坚持用 PAT：需在 GitHub → Settings → Developer settings → Personal access tokens 生成，勾选 `repo` 权限，且**只能由用户自己粘贴**，AI 不得记录或回显该 Token。

### 路线三：仓库已存在（复用旧仓库）

```powershell
git remote add origin <已有仓库地址>
git fetch origin
git push -u origin main
```

若报 `rejected (fetch first)` → 说明远端有内容，**停止**，让用户决定是合并还是另建仓库，**禁止 force push**。

---

## 8. 阶段 F：验收

### F1. 本地校验

```powershell
git log --oneline -1
git status
git ls-files | Measure-Object -Line
```

期望：有 1 条提交记录、工作区干净、文件数合理（通常几十到几百个）。

### F2. 远端校验（关键）

让用户打开仓库页面，确认：

- [ ] 标题旁显示 **`Private`** 徽章
- [ ] 能看到 `default.custom.yaml`、`cn_dicts/` 等文件
- [ ] 搜索 `userdb` **无任何结果**

### F3. 记录备份信息

在仓库根目录建 `BACKUP-NOTES.md`（可选）：

```markdown
# 备份说明
- 备份对象：小狼毫 Weasel + 雾凇拼音 rime-ice
- 备份范围：仅配置与词库源文件，不含用户词频(.userdb)
- 恢复方法：见 restore-rime.ps1（一键恢复脚本）
- 最后备份：YYYY-MM-DD
```

---

## 9. 恢复流程（换电脑 / 崩溃重装）

> **首选：直接用第 16 节的 `restore-rime.ps1` 一键脚本**，下面为手动版，供理解原理或脚本失败时兜底。

### 场景一：新电脑全新安装（手动版）

```powershell
# 1. 先装好小狼毫（稳定版），启动一次让它生成默认用户目录
# 2. 退出输入法（关键：必须先杀服务，否则文件占用）
taskkill /F /IM WeaselServer.exe   2>$null
taskkill /F /IM WeaselDeployer.exe 2>$null
Start-Sleep 2

# 3. 备份新机默认目录（保险）
$RIME = Join-Path $env:APPDATA 'Rime'
if ((Test-Path $RIME) -and -not (Test-Path "$RIME.bak")) {
    Copy-Item $RIME "$RIME.bak" -Recurse
}

# 4. 克隆配置到临时目录
$tmp = Join-Path $env:TEMP 'rime-restore'
git clone https://github.com/<用户名>/rime-config-backup.git $tmp

# 5. 把配置复制进 Rime（保留本机 installation.yaml/user.yaml/.userdb）
Get-ChildItem $tmp -Force | Where-Object {
    $_.Name -notin @('.git','installation.yaml','user.yaml') -and
    $_.Name -notlike '*.userdb*'
} | ForEach-Object { Copy-Item $_.FullName (Join-Path $RIME $_.Name) -Recurse -Force }

# 6. 重新部署（动态查找部署器，避免写死版本号）
$deployer = Get-ChildItem 'C:\Program Files\Rime' -Recurse -Filter 'WeaselDeployer.exe' |
            Select-Object -First 1
& $deployer.FullName /deploy
```

**要点**：

- 用「复制进已有 Rime 目录」而非「整个替换目录」，保留本机 `installation.yaml`/`user.yaml`/`.userdb`。
- 用户名不同的新电脑照样覆盖到 `%APPDATA%\Rime`，路径自动指向当前用户，无需改配置。

### 场景二：配置被玩坏了，想回滚

```powershell
Set-Location $RIME
git status                    # 看改了哪些
git diff                      # 看具体改动
git checkout -- .             # 丢弃所有本地修改，回到上次备份
```

然后重新部署（托盘右键→重新部署，或执行上面的 WeaselDeployer 命令）。

---

## 10. 必须停下来问用户的 8 种情形

AI 遇到以下任一情况，**立即中止并说明原因**，不得自行决断：

1. `$RIME` 目录不存在或为空。
2. `$RIME` 下已存在 `.git`（可能是 plum 管理）。
3. `git ls-files` 清单中出现 `userdb` / `sync` / `build` / `trash` / `.bin`。
4. 远端仓库已存在内容，`push` 被拒绝。
5. 用户尚未明确确认「`custom_phrase.txt` 可以上云」。
6. 需要用户输入 GitHub 密码 / PAT / 完成浏览器授权。
7. 仓库可见性无法确认为 Private。
8. 任何命令返回非预期错误且原因不明。

---

## 11. 故障排查表

| 现象                                  | 原因                       | 解决                                                                                 |
| ----------------------------------- | ------------------------ | ---------------------------------------------------------------------------------- |
| `git ls-files` 里有 `build/`/`trash/` | `.gitignore` 未生效（已被 add） | `git rm -r --cached build trash` 后重新提交                                             |
| push 报 `Authentication failed`      | 用了账号密码而非 Token/GCM       | 改用 Git Credential Manager 浏览器授权                                                    |
| push 报 `rejected (fetch first)`     | 远端已有提交                   | 停止，让用户决定合并或换仓库                                                                     |
| 恢复后输入法还是默认朙月拼音                      | 未重新部署 / 配置放错层级           | 检查 `default.custom.yaml` 是否在用户目录根，再重新部署                                            |
| 恢复后 F4 找不到雾凇                        | 文件被放进子文件夹                | 配置必须平铺在 `%APPDATA%\Rime` 根目录，不能套一层 `full/`                                         |
| 覆盖时提示文件被占用                          | 没杀 WeaselServer          | 先 `taskkill /F /IM WeaselServer.exe` 再覆盖                                           |
| 中文文件名乱码                             | 终端编码                     | `chcp 65001`                                                                       |
| 每次 `git status` 一堆改动                | 行尾符转换                    | `git config core.autocrlf false`                                                   |
| 部署器路径找不到                            | 版本号写死导致失效                | 用 `Get-ChildItem 'C:\Program Files\Rime' -Recurse -Filter WeaselDeployer.exe` 动态查找 |
| 提交体积异常大                             | 误提交 `.userdb`            | 见第 12 节应急                                                                          |

---

## 12. 事故应急：误把隐私推到 GitHub

### 情况 A：仓库仍是 Private

风险可控。执行：

```powershell
git rm -r --cached .
git add .
git commit -m "fix: 移除用户数据文件"
git push
```

> 注意：**历史提交里仍有残留**。若要彻底清除，需用 `git filter-repo` 重写历史，或**删仓库重建**（私有仓库推荐后者，最省事）。

### 情况 B：仓库被设为 Public

1. **立刻**在 GitHub 网页 → Settings → Danger Zone → Change visibility 改回 Private。
2. 视为已泄露，评估 `.userdb` 中是否含密码、身份证号等信息。
3. 必要时删除仓库重建，并更换相关密码。

---

## 13. 日常增量备份（可选）

配置改动后（如新增自定义短语、调整方案），执行：

```powershell
Set-Location $RIME
git add .
git commit -m "update: $(Get-Date -Format 'yyyy-MM-dd HH:mm') 配置更新"
git push
```

建议做成桌面脚本 `backup-rime.ps1`：

```powershell
chcp 65001 | Out-Null
Set-Location "$env:APPDATA\Rime"
git add .
git commit -m "auto backup $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
git push
Write-Host "✅ 备份完成" -ForegroundColor Green
Read-Host "按回车关闭"
```

---

## 14. 附录：Rime 文件分类速查

| 文件/目录                   | 性质        | 是否备份      |
| ----------------------- | --------- | --------- |
| `default.custom.yaml`   | 全局配置      | ✅         |
| `weasel.custom.yaml`    | 小狼毫外观/行为  | ✅         |
| `*.schema.yaml`         | 输入方案定义    | ✅         |
| `*.custom.yaml`         | 方案补丁      | ✅         |
| `cn_dicts/` `en_dicts/` | 词库源文件     | ✅         |
| `lua/`                  | Lua 扩展脚本  | ✅         |
| `opencc/`               | 简繁转换配置    | ✅         |
| `custom_phrase.txt`     | 自定义短语     | ✅（先确认无隐私） |
| `build/`                | 编译产物      | ❌ 可重建     |
| `trash/`                | 升级废弃旧文件   | ❌ 可删除     |
| `*.bin`                 | 编译后的二进制   | ❌ 可重建     |
| `*.userdb/`             | 用户词频、输入历史 | ❌ **含隐私** |
| `sync/`                 | Rime 同步数据 | ❌         |
| `installation.yaml`     | 设备标识、同步路径 | ❌（新机重建）   |
| `user.yaml`             | 用户运行时状态   | ❌（新机重建）   |

---

## 15. 一句话总结

> **备份「配置」，不备份「记录」；仓库必须私有；push 前必看 `git ls-files`；恢复前必杀 WeaselServer。**

---


## 16. 一键恢复脚本 `restore-rime.ps1`

> 换电脑/重装时用。新电脑上：**装好小狼毫（稳定版）→ 装好 Git → 把本脚本放桌面 → 把第 3 行的仓库地址改成你自己的 → 右键“用 PowerShell 运行”**，全程无需手动。

```powershell
# ===== restore-rime.ps1  小狼毫+雾凇 一键恢复 =====
chcp 65001 | Out-Null
$ErrorActionPreference = 'Stop'
$Repo   = 'https://github.com/<你的用户名>/rime-config-backup.git'   # ← 改成你的仓库地址
$Rime   = Join-Path $env:APPDATA 'Rime'

Write-Host '【1/5】退出小狼毫服务...' -ForegroundColor Cyan
taskkill /F /IM WeaselServer.exe   2>$null
taskkill /F /IM WeaselDeployer.exe 2>$null
Start-Sleep 2

Write-Host '【2/5】备份新机默认目录到 Rime.bak...' -ForegroundColor Cyan
if ((Test-Path $Rime) -and -not (Test-Path "$Rime.bak")) {
    Copy-Item $Rime "$Rime.bak" -Recurse
}

Write-Host '【3/5】拉取你的配置...' -ForegroundColor Cyan
$tmp = Join-Path $env:TEMP 'rime-restore'
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
git clone $Repo $tmp

Write-Host '【4/5】覆盖配置(保留本机 installation.yaml/user.yaml/.userdb)...' -ForegroundColor Cyan
Get-ChildItem $tmp -Force | Where-Object {
    $_.Name -notin @('.git','installation.yaml','user.yaml') -and
    $_.Name -notlike '*.userdb*'
} | ForEach-Object {
    Copy-Item $_.FullName (Join-Path $Rime $_.Name) -Recurse -Force
}

Write-Host '【5/5】重新部署...' -ForegroundColor Cyan
$deployer = Get-ChildItem 'C:\Program Files\Rime' -Recurse -Filter 'WeaselDeployer.exe' |
            Select-Object -First 1
if ($deployer) { & $deployer.FullName /deploy } else {
    Write-Warning '没找到 WeaselDeployer，请手动：托盘右键→重新部署'
}

Write-Host '✅ 恢复完成！等1~2分钟部署完，按 F4 选「雾凇拼音」即可' -ForegroundColor Green
Read-Host '按回车关闭'
```

**脚本替你做对的 3 件关键事**：
1. 先杀 `WeaselServer` 再覆盖文件（不冲突、不占用）。
2. 保留本机的 `installation.yaml` / `user.yaml` / `.userdb`（不把旧机状态和隐私带过来）。
3. 动态查找部署器（不怕小狼毫版本号变化导致路径失效）。

---

## 给用户的启动话术（复制给 AI 即可）

> 请读取 `rime-github-backup.md`，从阶段 A 开始逐步执行，每阶段完成后向我汇报；遇到第 10 节列出的任何情形必须停下来问我，不要自行决定。换电脑恢复时，直接用第 16 节的 `restore-rime.ps1`。

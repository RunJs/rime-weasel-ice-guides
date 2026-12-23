# 小狼毫（Weasel）更新失败与升级后候选窗消失 —— 排障复盘与修复指南

> 适用系统：Windows 10 / 11（实测 Windows 10 19045，无代理直连网络）
> 涉及版本：小狼毫 Weasel 0.17.4 → 0.18.0（2026-12-18 发布）
> 故障现象 A：托盘 / 开始菜单点「检查新版本」，弹窗 `检索更新信息时发生错误；您已经连接互联网了吗？请稍后再试。`
> 故障现象 B：手动升级到 0.18.0 后，能打字但**候选窗空白 / 无法预览候选词**，并弹出 `IPC exception: boost::archive::archive_exception: input stream error`
> 实测日期：2026-12-23
>
> **一句话结论**：不是断网，也不是升级把输入法搞坏了。更新链路的三跳里有两跳被网络环境卡住（GitHub Pages 的 4 个 IP 有 2 个被黑洞、release CDN 域名被 DNS 污染成 `127.0.0.1`）；升级后报错则是旧版 `weasel.dll` 仍留在已运行进程的内存里，**重启电脑即恢复**。

---

## 一、故障现象

### A. 更新器报错（升级前）

- 小狼毫 0.17.4 托盘右键 →「检查新版本」，或开始菜单 →「【小狼毫】检查新版本」，弹出：

  > 检索更新信息时发生错误；您已经连接互联网了吗？请稍后再试。

- 同期浏览器能正常打开 `github.com`，`api.github.com` 也通，看起来「网络没问题」。
- 手动从 GitHub Releases 下载 `weasel-0.18.0.0-installer.exe`，连接在 `release-assets.githubusercontent.com:443` 处失败。

### B. 升级后候选窗消失（升级后首次出现）

- 静默安装 0.18.0 成功，注册表版本号已是 `0.18.0.0`，服务 `WeaselServer.exe` 已启动。
- 但打字时**没有候选词窗口**，随后弹出 `IPC exception`：

  ```
  boost::archive::archive_exception: input stream error
  ```

- 重启电脑后，输入法完全恢复正常，候选窗、词库、自定义配置都在。

---

## 二、根因：三层叠加（附实测数据）

### 2.0 先看更新链路长什么样

小狼毫的更新器是内置的 **WinSparkle**（`WinSparkle.dll`）。它检查更新的地址写死在 `WeaselServer.exe` 里（0.17.4 与 0.18.0 一致，0.18.0 并没有改地址，所以**只升级不修网络，以后还会复发**）：

```
WeaselServer.exe ──► http://rime.github.io/release/weasel/appcast.xml   (第 1 跳)
                        │ 301 重定向
                        ▼
                     https://rime.im/release/weasel/appcast.xml        (第 2 跳)
                        │ appcast 里 <enclosure url="...">
                        ▼
                     https://github.com/rime/weasel/releases/download/0.18.0/weasel-0.18.0.0-installer.exe
                        │ 302 重定向
                        ▼
                     https://release-assets.githubusercontent.com/...  (第 3 跳)
```

任何一跳超时或连不上，WinSparkle 都只会报同一句「检索更新信息时发生错误」。所以必须分段测。

### 2.1 第一层：`rime.github.io` 的 4 个 IP 里有 2 个被黑洞

`rime.github.io` 是 GitHub Pages，DNS 返回 4 个 Anycast IP 轮询：

| IP | TCP 连接实测（端口 80） | 结论 |
|---|---|---|
| `185.199.108.153` | 2500 ms 超时失败 | ❌ 被封 / 黑洞 |
| `185.199.109.153` | 95 ms，HTTP 301 | ✅ 正常 |
| `185.199.110.153` | 2503 ms 超时失败 | ❌ 被封 / 黑洞 |
| `185.199.111.153` | 93 ms，HTTP 301 | ✅ 正常 |

DNS 轮询会随机把请求带到坏 IP 上。WinSparkle / WinHTTP 在坏 IP 上要等很长的连接超时，直接超过更新器自己的超时阈值，于是报错。用 `curl` 不加干预实测，连接阶段每次要 **20.1 秒**（它依次试完坏 IP 才轮到好 IP）。

### 2.2 第二层：301 的落点 `rime.im` 用的是同一组 IP，同样踩雷

`rime.im` 解析结果同样是 `185.199.108~111.153`。即使第一跳通了，重定向到 `rime.im` 时若再次抽到 `108` / `110`，还要再白等一轮。

- 实测：只钉住 `rime.github.io` 时，整条链 `connect=12.6s / total=12.9s`（第一跳 0.2s，全部耗时耗在 `rime.im` 上）。
- 把 `rime.im` 也钉到可用 IP 后，整条链 **0.2~0.6 秒**完成。

> 所以 hosts 里要钉的不止 `rime.github.io`，**还有 `rime.im`**。

### 2.3 第三层：`release-assets.githubusercontent.com` 被 DNS 污染成 `127.0.0.1`

`github.com` 上的 release 下载会 302 跳到 `release-assets.githubusercontent.com`。本机系统 DNS 把这个域名解析成 **`127.0.0.1`**，于是 curl 报 `Failed to connect ... port 443`。

用公共 DoH 对照，真实地址是 `185.199.108~111.133`：

```powershell
# 系统解析（被污染）
Resolve-DnsName release-assets.githubusercontent.com -Type A
# 127.0.0.1

# 公共 DoH（真实）
curl "https://dns.alidns.com/resolve?name=release-assets.githubusercontent.com&type=A"
curl -H "accept: application/dns-json" "https://doh.pub/dns-query?name=release-assets.githubusercontent.com&type=A"
# 185.199.108.133 / 109.133 / 110.133 / 111.133
```

`github.com` 本身能连不代表能下附件——**附件走的是另一个域名**。把该域名 hosts 钉到真实 IP 后，13.2 MB 的安装包 2.2 秒下完，SHA-256 与 GitHub API 公布的 `digest` 完全一致。

### 2.4 升级后报错：旧版 TSF 组件留在内存里（不是装坏了）

0.18.0 更新说明里有一条关键变化：**移除旧版 WeaselIME（`.ime`），统一使用 TSF**，且 IPC 改为「按消息实际大小传输」，协议与 0.17.4 不兼容。

升级后实际状态：

- 安装目录：`C:\Program Files\Rime\weasel-0.18.0` 完整；旧目录 `weasel-0.17.4` 残留 39 个文件（旧服务当时还在运行，卸载程序删不干净）。
- 系统目录的 TSF 组件已被安装器替换为新版：
  - `C:\Windows\System32\weasel.dll`（1,076,736 字节）
  - `C:\Windows\SysWOW64\weasel.dll`（935,424 字节）
  - TSF TIP `{A3F4CDED-B1E9-41EE-9CA6-7B4D0DE6CB0A}` 的 `InprocServer32` 指向 `C:\WINDOWS\system32\weasel.dll`
- **但是**：升级前已经启动的程序（资源管理器、Chrome、微信、WorkBuddy……）内存里加载的仍是 **旧版 0.17.4 的 `weasel.dll`**。它按旧协议给新的 0.18.0 服务发消息，新服务按新格式解析失败 → `boost::archive::archive_exception: input stream error` → 候选项传不回来 → 候选窗空白。

**解决方式：重启电脑（或注销再登录）**，让所有进程加载新的 `weasel.dll`。配置在 `%APPDATA%\Rime`，安装器不会动它。

---

## 三、复查与诊断方法（可复制命令）

> 以下命令均在普通 PowerShell 里可跑（修改 hosts 除外）。先分层测，再动手修。

### 3.1 查当前版本、安装根与更新开关

```powershell
# 已安装版本
(Get-ItemProperty "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Weasel").DisplayVersion
# 当前生效的安装根
Get-ItemProperty "HKLM:\SOFTWARE\WOW6432Node\Rime\Weasel" | Select-Object InstallDir, WeaselRoot
# 自动检查更新开关（"1" 开 / "0" 关）
Get-ItemProperty "HKCU:\Software\Rime\Weasel\Updates" | Select-Object CheckForUpdates, LastCheckTime
```

### 3.2 找更新器真正请求的地址

```powershell
$exe = (Get-ItemProperty "HKLM:\SOFTWARE\WOW6432Node\Rime\Weasel").WeaselRoot + "\WeaselServer.exe"
$ascii = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($exe))
[regex]::Matches($ascii, 'https?://[A-Za-z0-9\.\-/_]+appcast\.xml') | ForEach-Object Value | Sort-Object -Unique
```

输出（0.17.4 / 0.18.0 相同）：

```
http://rime.github.io/release/weasel/appcast.xml
http://rime.github.io/testing/weasel/appcast.xml
```

### 3.3 分段测链路：DNS → TCP → TLS → HTTP → 重定向

```powershell
# 第 1 跳：看 301 目标和耗时（不要加 -L）
curl.exe -sS -m 25 -o NUL -w "code=%{http_code} ip=%{remote_ip} connect=%{time_connect} total=%{time_total} -> %{redirect_url}`n" `
  "http://rime.github.io/release/weasel/appcast.xml"

# 第 2 跳：跳转目标
curl.exe -sS -m 25 -o NUL -w "code=%{http_code} ip=%{remote_ip} connect=%{time_connect} total=%{time_total}`n" `
  "https://rime.im/release/weasel/appcast.xml"
```

结果解读：

- `connect` 很大（10~20 秒）但最终 `code=200`：说明 DNS 返回了多个 IP，客户端在坏 IP 上等超时才换下一个。
- 用 `--resolve` 逐个 IP 测，就能精确抓出坏 IP：

```powershell
foreach ($ip in '185.199.108.153','185.199.109.153','185.199.110.153','185.199.111.153') {
  curl.exe -sS -m 5 --connect-timeout 4 --resolve "rime.github.io:80:$ip" -o NUL `
    -w "github.io $ip => code=%{http_code} connect=%{time_connect}`n" "http://rime.github.io/release/weasel/appcast.xml"
  curl.exe -sS -m 5 --connect-timeout 4 --resolve "rime.im:443:$ip" -o NUL `
    -w "rime.im   $ip => code=%{http_code} connect=%{time_connect}`n" "https://rime.im/release/weasel/appcast.xml"
}
```

### 3.4 确认安装包下载域名是否被污染

```powershell
[Net.Dns]::GetHostAddresses('release-assets.githubusercontent.com') | ForEach-Object IPAddressToString
# 返回 127.0.0.1 即为污染；再用 3.3 的 --resolve 指向真实 IP 试下载

# 通过 API 取最新安装包地址，只下载前 2KB 验证附件域名是否可达
$rel = Invoke-RestMethod "https://api.github.com/repos/rime/weasel/releases/latest" -Headers @{ 'User-Agent' = 'check' }
$url = ($rel.assets | Where-Object { $_.name -like '*installer.exe' } | Select-Object -First 1).browser_download_url
curl.exe -sS -L -m 25 -r 0-2047 -o NUL -w "code=%{http_code} total=%{time_total}s`n" $url
# 若报 Failed to connect ... release-assets.githubusercontent.com，即该域名被污染/不可达
```

### 3.5 升级后组件错配的定位

```powershell
# 1) 哪些进程加载了旧版输入法组件（路径 + 文件大小/时间可判断版本）
foreach ($p in Get-Process) {
  try {
    $m = $p.Modules | Where-Object { $_.FileName -match 'weasel' }
    if ($m) { "{0} ({1}): {2}" -f $p.ProcessName, $p.Id, (($m | ForEach-Object FileName | Sort-Object -Unique) -join '; ') }
  } catch {}
}
# 2) 系统目录里的 DLL 是否已被替换为新版
Get-Item "C:\Windows\System32\weasel.dll","C:\Windows\SysWOW64\weasel.dll" | Select-Object FullName, Length, LastWriteTime
# 3) 服务端版本
Get-CimInstance Win32_Process | Where-Object Name -like '*Weasel*' | Select-Object Name, ProcessId, ExecutablePath, CommandLine
```

若系统目录 DLL 已是新版，而多数进程加载时间是重启前的——结论就是「等重启」，无需重装。

---

## 四、修复方案：一键脚本（推荐）

仓库附带两个文件，放在 `scripts/` 下：

| 文件 | 作用 |
|---|---|
| `scripts/fix-weasel-update.ps1` | 探测可用 IP → 写 hosts → 验证链路 → 恢复自动更新开关 → 清理旧版残留目录；加 `-Install` 还能下载并校验安装包 |
| `scripts/RUN-AS-ADMIN.cmd` | 双击自动提权（UAC）并调用上面的脚本 |

### 4.1 脚本做了什么

1. **实测挑选 IP**（不是写死）：用 curl + `--resolve` 对 4 个候选 IP 分别请求 `rime.github.io`（期望 301）和 `rime.im`（期望 200），再对 4 个 `.133` IP 请求 release 域名，取最快且通过的；
2. 备份原 hosts 为 `hosts-yyyyMMdd-HHmmss.bak`，重写带标记的托管区块：

   ```
   # >>> Weasel update fix (managed by fix-weasel-update.ps1) >>>
   <最快IP>  rime.github.io                    # Weasel appcast, 301 to rime.im
   <最快IP>  rime.im                           # redirect target of appcast
   <最快IP>  release-assets.githubusercontent.com
   # <<< Weasel update fix <<<
   ```

3. `ipconfig /flushdns`，再用**系统解析**验证整条链（appcast 200、安装包前 2KB 206/200）；
4. 把 `HKCU\Software\Rime\Weasel\Updates\CheckForUpdates` 写回 `"1"`；
5. 清理 `C:\Program Files\Rime` 下非当前 `WeaselRoot` 的 `weasel-*` 残留目录；
6. `-Install` 时：从 appcast 读最新版本与安装包 URL → 下载到 `%TEMP%\weasel-installers\` → 用 GitHub API 的 `digest` 校验 SHA-256 → 静默 `/S` 安装 → 重新写回 `CheckForUpdates=1`；
7. 全程写日志 `scripts\fix-weasel-update.log`（已在 `.gitignore` 忽略）。

### 4.2 用法

```powershell
# 只修更新通道（不装软件）
cd scripts
.\RUN-AS-ADMIN.cmd

# 或手动在「管理员 PowerShell」里：
powershell -NoProfile -ExecutionPolicy Bypass -File .\fix-weasel-update.ps1

# 修复 + 下载并静默升级到最新版
.\RUN-AS-ADMIN.cmd -Install
```

> 升级完成后**必须重启电脑**。脚本日志末尾也会提醒。

### 4.3 什么时候需要重跑

hosts 是静态快照，若哪天又出现同样的报错，直接重跑脚本即可重新挑 IP。若 4 个候选 IP 全部不通（`ERROR: no candidate IP passed the probes`），说明网络封锁策略变了，需要改候选段或改用代理，脚本不会破坏现有 hosts（探测失败时不写文件）。

---

## 五、纯手工修复与升级（不跑脚本也能过）

1. **以管理员身份**编辑 `C:\Windows\System32\drivers\etc\hosts`，追加（IP 以当时探测结果为准）：

   ```
   185.199.111.153  rime.github.io
   185.199.111.153  rime.im
   185.199.108.133  release-assets.githubusercontent.com
   ```

2. 刷新 DNS：

   ```powershell
   ipconfig /flushdns
   curl.exe -sS -L -m 20 -o NUL -w "code=%{http_code} total=%{time_total}s`n" "http://rime.github.io/release/weasel/appcast.xml"
   # 期望 code=200 且 total 小于 1 秒
   ```

3. 此时托盘「检查新版本」应能识别到 0.18.0。若想手动下载：

   ```powershell
   # 正常情况下直接下；若 release-assets 仍被污染，用 --resolve 绕过 DNS
   curl.exe -L -m 300 --resolve "release-assets.githubusercontent.com:443:185.199.108.133" `
     -o "$env:TEMP\weasel-0.18.0.0-installer.exe" `
     "https://github.com/rime/weasel/releases/download/0.18.0/weasel-0.18.0.0-installer.exe"

   # 校验 SHA-256（与 GitHub API 提供的 digest 对比）
   (Get-FileHash "$env:TEMP\weasel-0.18.0.0-installer.exe" -Algorithm SHA256).Hash
   curl.exe -sS -H "User-Agent: check" "https://api.github.com/repos/rime/weasel/releases/latest" | Select-String -Pattern '"digest"'
   ```

   0.18.0 安装包实测：大小 `13,225,678` 字节，SHA-256 `f2eebdc008df4516a3392fb581885974a1af4a66aef8609bbdc9f7910b9943a8`。

4. 运行安装包（保持「简体中文」按 `WeaselSetup /s` 的默认语言安装即可）。静默安装用 `installer.exe /S`。
5. **静默安装会把自动检查更新关掉**（安装脚本里 `IfSilent DisableAutoCheckUpdate`）。恢复方法二选一：

   ```powershell
   # 方式一：官方命令行
   & "C:\Program Files\Rime\weasel-0.18.0\WeaselSetup.exe" /eu
   # 方式二：改注册表字符串值
   Set-ItemProperty "HKCU:\Software\Rime\Weasel\Updates" -Name CheckForUpdates -Value "1"
   ```

6. **重启电脑**（让所有进程重新加载新版 `weasel.dll`）。
7. 按下方验收清单逐项确认。

---

## 六、验收清单（全部打勾才算完成）

- [ ] `curl.exe -sS -L -m 20 -o NUL -w "%{http_code} %{time_total}s" "http://rime.github.io/release/weasel/appcast.xml"` 返回 `200`，耗时 < 1 秒
- [ ] `[Net.Dns]::GetHostAddresses('release-assets.githubusercontent.com')` 不再返回 `127.0.0.1`
- [ ] 注册表 `Uninstall\Weasel` 的 `DisplayVersion` 为目标版本（如 `0.18.0.0`）
- [ ] `HKCU\Software\Rime\Weasel\Updates\CheckForUpdates` 为 `"1"`
- [ ] `C:\Program Files\Rime` 下不再残留旧版 `weasel-0.17.4` 目录（可选，脚本会清理）
- [ ] 重启后，托盘「检查新版本」不再报错（显示已是最新或给出升级提示）
- [ ] 各程序打字候选窗正常，不再弹 `IPC exception`
- [ ] `%APPDATA%\Rime` 下的配置、词库、`weasel.custom.yaml` 原样保留

---

## 七、避坑清单（本次真实踩过的坑）

1. **「能打开 github.com」≠「能下 release 附件」**。附件 302 到 `release-assets.githubusercontent.com`，在本网络被 DNS 污染成 `127.0.0.1`。下载失败要单独查这个域名。
2. **只钉 `rime.github.io` 不够**。301 落点 `rime.im` 共用同一组 Anycast IP，实测整条链因此白等 12.6 秒；两个域名都要钉到可用 IP。
3. **升级完先别下结论「输入法被搞坏」**。已运行进程内存里的旧版 `weasel.dll` 与新服务协议不兼容，会报 `boost::archive::archive_exception: input stream error` 且候选窗空白。先重启，再判断。
4. **静默安装 `/S` 会关闭自动检查更新**。装完记得 `/eu` 或把 `CheckForUpdates` 改回 `1`。
5. **脚本里不要用 `Start-Process -Wait` 等 NSIS 安装器**。小狼毫安装器结束时会把常驻进程 `WeaselServer.exe` 拉起来，`-Wait` 会等整棵进程树，脚本从此卡住、后续步骤（恢复开关、清理、校验）全部不会执行。改用 `[Diagnostics.Process]::Start(...)` + `.WaitForExit()` 只等安装器本身。
6. **PowerShell 5.1 下 `$ErrorActionPreference='Stop'` 会让 curl 的 stderr 直接终止探测循环**。被封锁 IP 必然超时并向 stderr 报错，探测函数里必须临时 `Continue`，否则第一个坏 IP 就把脚本打断。
7. **TCP 能连不代表下载快**。实测 release 的 `.108.133` 下载 2.2 秒，`.110.133` 同一文件要 20.9 秒；脚本按完整 HTTP 请求耗时选 IP，而不是只看 TCP 握手。
8. **hosts 不是永久解**。IP 若再被封需重跑脚本重新挑选；不要在 hosts 里堆一堆没验证过的「GitHub 加速 IP」，容易把能用的域名也带偏。

---

## 八、本次实测数据与时间线

### 关键实测值（2026-12-23，无代理）

| 测试项 | 结果 |
|---|---|
| `rime.github.io` 4 IP，端口 80 | `.108.153` 超时；`.109.153` 95 ms 通过；`.110.153` 超时；`.111.153` 93 ms 通过 |
| `rime.im` 443，逐 IP | `.108.153` 连接失败（code 000）；`.109.153` 200 / 96 ms；`.111.153` 200 / 92 ms |
| 不干预时 appcast 整链 | `connect≈20.1s`（依次试坏 IP） |
| 只钉 `rime.github.io` 时整链 | `connect=12.60s / total=12.97s` |
| 同时钉 `rime.github.io` + `rime.im` 后 | `total≈0.2~0.6s`，`code=200` |
| release 域名系统解析 | `127.0.0.1`（污染） |
| release 域名真实 IP（alidns / doh.pub DoH） | `185.199.108~111.133` |
| 安装包下载（钉 `.108.133` / `.110.133`） | 2.18 s / 20.93 s，大小均 13,225,678 字节，SHA-256 一致 |
| 静默安装后 `CheckForUpdates` | 被置为 `0`（已恢复为 `1`） |
| 升级后旧目录残留 | `weasel-0.17.4` 残留 39 个文件、8.3 MB |
| 重启后 appcast 整链实测 | `code=200 total=0.59s` |

### 时间线

1. `10:17` 复现更新报错；定位到 `WeaselServer.exe` 内 `http://rime.github.io/.../appcast.xml`，并测出 4 IP 中 2 个被封。
2. `10:20` 发现 301 落点 `rime.im` 同样落在坏 IP 上；`release-assets.githubusercontent.com` 被解析到 `127.0.0.1`，公共 DoH 证实真实 IP。
3. `10:22` 用 `--resolve` 绕过污染下载 0.18.0 安装包，SHA-256 与 GitHub API `digest` 一致。
4. `10:46` 管理员脚本写入 hosts，静默升级 0.18.0 成功（`10:47` 新目录与服务就绪）。
5. `10:53` 用户反馈 `IPC exception` + 候选窗空白；确认系统目录 DLL 已为新版、但旧版组件仍留在多个运行中进程内存里。同时发现首版脚本因 `Start-Process -Wait` 卡在安装器这一步，未执行后续恢复操作。
6. `11:03` 第二版脚本首次探测因 `curl` stderr 触发终止，暴露另一个脚本坑。
7. `11:05` 用户重启；`11:08` 服务与输入法恢复；`11:11` 实测 appcast 整链 0.59 秒、`CheckForUpdates=1`，确认正常。
8. 将经验整理为本指南 + 修正后的 `scripts/fix-weasel-update.ps1`（补上 `rime.im`、错误处理、动态版本下载与 SHA-256 校验）。

---

## 九、给 AI 助手的速查卡

**遇到「小狼毫更新失败 / 检索更新信息时发生错误」按此顺序排查：**

1. 读注册表确认版本与 `CheckForUpdates`；扫 `WeaselServer.exe` 字符串拿到 appcast 地址（当前为 `http://rime.github.io/release/weasel/appcast.xml`）。
2. 分段测：第一跳、301 落点（`rime.im`）、安装包域名（`release-assets.githubusercontent.com`）；每一跳再逐 IP `--resolve` 测，别只看「浏览器能上 GitHub」。
3. 系统 DNS 解析与公共 DoH 对照，识别污染。
4. 修复：用 `scripts/fix-weasel-update.ps1`（写入 `rime.github.io` / `rime.im` / `release-assets.githubusercontent.com` 三条 hosts，并验证整链），或手工照第五节。
5. 下载的安装包必须校验 SHA-256 与 GitHub API `digest` 一致再安装；静默安装后把 `CheckForUpdates` 写回 `"1"`。

**遇到「升级后 IPC exception / boost::archive::archive_exception: input stream error / 无候选窗」：**

- 先确认版本确实升上去了、系统目录 `weasel.dll` 已更新；然后**重启**。不要重装、不要删 `%APPDATA%\Rime`。
- 若用户拒绝重启，可逐个重启仍加载旧 `weasel.dll` 的应用与资源管理器，但重启最彻底。

**关键资产表**

| 项 | 值 |
|---|---|
| appcast（含 301） | `http://rime.github.io/release/weasel/appcast.xml` → `https://rime.im/release/weasel/appcast.xml` |
| appcast 候选 IP | `185.199.108~111.153`（.108/.110 实测被封） |
| release 候选 IP | `185.199.108~111.133` |
| 更新开关 | `HKCU\Software\Rime\Weasel\Updates\CheckForUpdates` = `"1"` |
| 安装根 | `HKLM\SOFTWARE\WOW6432Node\Rime\Weasel\WeaselRoot` |
| TSF TIP CLSID | `{A3F4CDED-B1E9-41EE-9CA6-7B4D0DE6CB0A}` |
| 用户配置 | `%APPDATA%\Rime`（升级不动它；操作前建议备份） |
| 静默安装参数 | `/S`（注意会关自动更新检查，用 `/eu` 恢复） |

**红线**：改 hosts 前必须备份；探测失败不得写 hosts；下载的安装包 SHA-256 不一致不得执行；任何情况下不删除用户配置目录。

---

## 十、一句话总结

> **小狼毫更新失败是「检查更新的 GitHub Pages IP 有一半被封 + 跳转目标 rime.im 同病 + 下载域名被 DNS 污染成 127.0.0.1」三层叠加；把这三个域名钉到实测可用的 IP 就能秒过。升级后候选窗消失则是旧版组件滞留内存，重启即好——顺手记得把静默安装关掉的自动更新开关再打开。**

# 微软拼音「幽灵输入法」彻底清理 —— 复盘总结与教程

> 适用系统：Windows 10/11
> 故障现象：卸载微软拼音后，输入法列表里残留一个删不掉的幽灵项，显示为「输入法(仅桌面)」，以及语言选项里一个空白的「中文(简体，中国)」条目。
> 本文既是本次故障的完整复盘，也是一份给后来者的排查教程。

---

## 一、故障现象

卸载「微软拼音」输入法后，在「设置 → 时间和语言 → 语言 → 中文 → 选项 → 键盘」里，仍残留一个幽灵项：

1. **键盘列表**里多出一个「输入法(仅桌面)」，且「删除」按钮是**灰色禁用**的，点不动；
2. 「替代默认输入法」下拉里，多出一个**空白**的「中文(简体，中国) -」条目。

这两个幽灵项删不掉、重启无效，但**完全不影响正常输入法（如小狼毫）使用**——纯粹是视觉和切换上的干扰。

---

## 二、故障根因

**一句话：微软拼音的「输入法登记信息」被删了一半，剩下一半成了孤魂。**

Windows 的输入法分两个层面：

| 层面 | 作用 | 卸载时应清理 |
|---|---|---|
| **TIP 注册**（`HKLM\...\CTF\TIP`） | 让系统「认识」这个输入法 | 卸载程序负责删 |
| **用户输入法清单**（系统 API `Get-WinUserLanguageList` 背后的数据） | 记录「当前用户启用了哪些输入法」 | **卸载程序常常漏掉这一层** |

关键结论：**卸载微软拼音后，`HKLM\...\CTF\TIP` 里的 TIP 注册已经没了，但「用户输入法清单」里还残留着一条指向微软拼音的记录**。系统读清单时发现这条记录对应的输入法组件已不存在，就渲染出一个「名字空了、壳还在」的幽灵项——这就是「输入法(仅桌面)」。

---

## 三、正确的排查与解决（核心，照做即可）

### 第 1 步：用系统 API 看清「真实输入法清单」

不要一上来就翻注册表。直接用 PowerShell 查询系统真正登记的输入法：

```powershell
Get-WinUserLanguageList | ForEach-Object {
  Write-Output ("语言: " + $_.LanguageTag)
  $_.InputMethodTips | ForEach-Object { Write-Output ("    输入法: " + $_) }
}
```

正常输出形如：

```
语言: zh-Hans-CN
    输入法: 0804:{A3F4CDED-B1E9-41EE-9CA6-7B4D0DE6CB0A}{3D02CAB6-2B8E-4781-BA20-1C9267529467}
    输入法: 0804:{81D4E9C9-1D3B-41BC-9E6C-4B40BF79E35E}{FA550B04-5AD7-411F-A5AC-CA038EC515D7}   ← 这就是幽灵
语言: en-US
    输入法: 0409:00000409
```

**识别幽灵项的方法**：每个输入法由「语言 ID + 两个 GUID」组成。第一个 GUID 是输入法本体（TIP CLSID），第二个 GUID 是语言配置文件（Profile）。微软拼音的 TIP CLSID 是 `{81D4E9C9-1D3B-41BC-9E6C-4B40BF79E35E}`（或 `{6A498709-E00B-4C45-A018-8F9E4081AE40}`），看到它，就是幽灵。

> 小狼毫 Weasel 的 TIP CLSID 是 `{A3F4CDED-B1E9-41EE-9CA6-7B4D0DE6CB0A}`，**绝不能删**。

### 第 2 步：用系统 API 精确移除幽灵项

```powershell
$ghost = "0804:{81D4E9C9-1D3B-41BC-9E6C-4B40BF79E35E}{FA550B04-5AD7-411F-A5AC-CA038EC515D7}"

$langs = Get-WinUserLanguageList
$zh = $langs | Where-Object { $_.LanguageTag -eq "zh-Hans-CN" }
$newTips = $zh.InputMethodTips | Where-Object { $_ -ne $ghost }
$zh.InputMethodTips.Clear()
foreach ($t in $newTips) { $zh.InputMethodTips.Add($t) }
Set-WinUserLanguageList $langs -Force
```

> 把 `$ghost` 换成你第 1 步查到的幽灵项完整字符串（`语言ID:第一个GUID第二个GUID` 格式，注意中间**没有**分隔符）。

### 第 3 步：注销重登（或重启）生效

**关键**：改完必须**注销并重新登录**（或重启），语言栏才会刷新。这是本方案能一次到位的关键——之前的失败多半卡在这一步，以为改注册表就能即时生效，其实 CTF 有缓存。

### 第 4 步：验证

重新查一次清单，确认幽灵项没了；再打开「语言选项」，确认「输入法(仅桌面)」已消失。

---

## 四、❌ 走过的弯路（务必避开）

本次排查绕了很多路，总结成「三不」教训：

### 1. 不要手动改注册表去删残留

幽灵项的登记信息散落在注册表多处（`Assemblies`、`SortOrder\AssemblyItem`、`InputSession`、`CTF\TIP`、`Keyboard Layout\Preload`……），手动删**极易漏**，且 CTF 有缓存，改了界面也不刷新。**首选系统 API（`Get/Set-WinUserLanguageList`），一条命令定位 + 一条命令删除，干净彻底。**

### 2. 不要去夺权硬删受保护的 CLSID

`HKLM\SOFTWARE\Classes\CLSID\{81D4E9C9-...}` 这类微软拼音 CLSID 受 Windows 资源保护（TrustedInstaller）锁定，删了会被系统自愈重建，且它们**不是输入法本体**，删不删都不影响列表。这是死胡同。

### 3. 不要误删小狼毫的 TIP

**高危陷阱**：网上流传的某些「清理幽灵输入法.reg」，会把小狼毫的 TIP CLSID `{A3F4CDED-B1E9-41EE-9CA6-7B4D0DE6CB0A}` 当成「旧版 IME 残留」删掉——**这是错的**，导入会直接毁掉小狼毫。动手前务必用以下命令核实每个 GUID 是谁：

```powershell
# 查某个 CLSID 是谁（返回 Weasel 就是小狼毫，返回 CImeServerChs 就是微软拼音）
(Get-ItemProperty "HKLM:\SOFTWARE\Classes\CLSID\{GUID}")."(default)"
```

---

## 五、技术要点速查表

| 项 | 值 / 结论 |
|---|---|
| 幽灵项身份 | 卸载残留的「用户输入法清单」记录 |
| 权威查询命令 | `Get-WinUserLanguageList` |
| 权威删除命令 | `Set-WinUserLanguageList` |
| 微软拼音 TIP CLSID | `{81D4E9C9-...}` / `{6A498709-...}` |
| 小狼毫 TIP CLSID（勿删） | `{A3F4CDED-B1E9-41EE-9CA6-7B4D0DE6CB0A}` |
| 生效条件 | 注销重登或重启 |
| 菜单枚举源 | 系统 API 背后的「用户输入法清单」，不是注册表单点 |

---

## 六、一句话总结

> **卸载输入法残留幽灵项，别翻注册表、别夺权删 CLSID，直接 `Get-WinUserLanguageList` 看清单、`Set-WinUserLanguageList` 删掉那条记录，注销重登就完事。**

---

## 附：本次故障时间线（复盘记录）

1. 初始：误判幽灵源头在 `HKCU\...\CTF\TIP\{81D4E9C9}`，删除后无效。
2. 二次：误判在 `HKLM\Classes\CLSID` 的两个僵尸键，夺权删除后系统重建，且不影响列表。
3. 三次：定位到 `Assemblies`/`SortOrder` 下的失效 Profile GUID，删除后仍无效。
4. 四次（最终）：改用系统 API `Get-WinUserLanguageList` 看清真实清单，发现 `zh-Hans-CN` 下登记了两条（小狼毫 + 微软拼音幽灵），用 `Set-WinUserLanguageList` 移除幽灵项，注销重登后**彻底消失**。

> 教训：排查输入法问题，**永远先问系统 API**，而不是凭经验猜注册表位置。

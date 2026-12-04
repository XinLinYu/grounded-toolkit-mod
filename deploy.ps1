# ==============================================================================
# 文件：deploy.ps1
# 职责：GroundedQoL 一键固定并校验已验收隔离跳板页版 UE4SS.dll 暂存副本、
#       编译 Release x64 悬浮菜单 DLL、部署到本机 Steam 游戏目录，并以同卷原子替换
#       打包可直接分发给联机队友的绿色安装包（dist/GroundedQoL_v<VERSION>.zip）。
# 使用示例：
#   powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -GameDir "G:\SteamLibrary\steamapps\common\Grounded"
#   powershell -ExecutionPolicy Bypass -File .\deploy.ps1 -Ue4ssDllPath "F:\Xinlindeyu\ue4ss-build\out\UE4SS.dll"
# ==============================================================================
param(
    [string]$GameDir = 'G:\SteamLibrary\steamapps\common\Grounded',
    [string]$Ue4ssDllPath = 'F:\Xinlindeyu\ue4ss-build\out\UE4SS.dll',
    [string]$DistDir = ''
)

$ErrorActionPreference = 'Stop'

# 注册同卷原子覆盖 Win32 API（MoveFileExW + MOVEFILE_REPLACE_EXISTING，不先删除旧目标文件）
if (-not ('GqolWin32File' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class GqolWin32File {
    public const uint MOVEFILE_REPLACE_EXISTING = 0x00000001;

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool MoveFileExW(string lpExistingFileName, string lpNewFileName, uint dwFlags);
}
'@
}

# 计算仓库根目录、单一版本来源 VERSION 与目标游戏 UE4SS Mod 部署路径
$projRoot = $PSScriptRoot
$versionFile = Join-Path $projRoot 'VERSION'
if (-not (Test-Path -LiteralPath $versionFile -PathType Leaf)) {
    Write-Error "未找到版本文件: $versionFile"
    exit 1
}
$appVersion = (Get-Content -LiteralPath $versionFile -Raw -Encoding UTF8).Trim()
if (-not $appVersion) {
    Write-Error "版本文件内容为空: $versionFile"
    exit 1
}

$win64Dir = Join-Path $GameDir 'Maine\Binaries\Win64'
$ue4ssDir = Join-Path $win64Dir 'ue4ss'
$modDest  = Join-Path $ue4ssDir 'Mods\GroundedQoL'
$targetUe4ssDll = Join-Path $ue4ssDir 'UE4SS.dll'
$resolvedDistDir = Join-Path $projRoot 'dist'
if ($DistDir) { $resolvedDistDir = $DistDir }

# 0. 安全拦截：若游戏进程正在运行，DLL 文件会被锁定导致覆写失败
$proc = Get-Process -Name 'Maine-Win64-Shipping','Grounded' -ErrorAction SilentlyContinue
if ($proc) {
    Write-Error "检测到《Grounded》正在运行 (PID: $($proc.Id -join ', '))，请先关闭游戏再部署！"
    exit 1
}

# 1. 读取已验收隔离版构建清单并核验仓库内补丁文件未被篡改
$manifestPath = Join-Path $projRoot 'patches\ue4ss-v4.0.0-isolated.manifest.json'
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    Write-Error "未找到隔离版 UE4SS 构建验收清单: $manifestPath"
    exit 1
}
$manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
$expectedSha256 = ([string]$manifest.ue4ssDll.sha256).Trim().ToUpperInvariant()
$expectedSize = [int64]$manifest.ue4ssDll.sizeBytes
$expectedPatchRel = ([string]$manifest.patchFile).Trim()
$expectedPatchSha256 = ([string]$manifest.patchSha256).Trim().ToUpperInvariant()
$unpatchedOfficialSha256 = ([string]$manifest.unpatchedOfficialSha256).Trim().ToUpperInvariant()
if ($expectedSha256 -notmatch '^[0-9A-F]{64}$' -or $expectedSize -le 0 -or -not $expectedPatchRel -or $expectedPatchSha256 -notmatch '^[0-9A-F]{64}$') {
    Write-Error "构建验收清单字段无效: $manifestPath"
    exit 1
}

$patchPath = Join-Path $projRoot $expectedPatchRel
if (-not (Test-Path -LiteralPath $patchPath -PathType Leaf)) {
    Write-Error "未找到清单记录的补丁文件: $patchPath"
    exit 1
}
$actualPatchSha256 = (Get-FileHash -LiteralPath $patchPath -Algorithm SHA256).Hash.ToUpperInvariant()
if ($actualPatchSha256 -ne $expectedPatchSha256) {
    Write-Error "补丁文件已被修改（当前=$actualPatchSha256，清单=$expectedPatchSha256），请重新编译校验隔离版 UE4SS.dll 并更新清单。"
    exit 1
}

if (-not $Ue4ssDllPath -or -not (Test-Path -LiteralPath $Ue4ssDllPath -PathType Leaf)) {
    Write-Error "缺少隔离版 UE4SS.dll 构建产物: $Ue4ssDllPath（禁止回退到游戏目录现有文件，请先运行 scripts/build_ue4ss.ps1 编译并通过 -Ue4ssDllPath 指定）"
    exit 1
}
$fullInputUe4ss = [System.IO.Path]::GetFullPath($Ue4ssDllPath)
$fullTargetUe4ss = [System.IO.Path]::GetFullPath($targetUe4ssDll)
if ($fullInputUe4ss -ieq $fullTargetUe4ss) {
    Write-Error "禁止直接引用目标游戏目录内的 UE4SS.dll（$fullInputUe4ss），请传入独立构建产物路径！"
    exit 1
}

# 2. 先固定本次部署的暂存副本并用只读共享锁固定内容，再按清单正向校验这份副本（杜绝校验与取件间 TOCTOU 替换）
$runTempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("gqol_deploy_" + [Guid]::NewGuid().ToString('N'))
$stagedUe4ssPath = Join-Path $runTempDir 'UE4SS.dll'
$pinnedUe4ssStream = $null
$tmpZipPath = $null

try {
    New-Item -ItemType Directory -Force -Path $runTempDir | Out-Null
    Copy-Item -LiteralPath $fullInputUe4ss -Destination $stagedUe4ssPath -Force

    # 持有 FileShare.Read 只读句柄直至脚本退出：运行期间外部无法覆写或删除该暂存副本，但允许后续只读复制至安装目录与 ZIP
    $pinnedUe4ssStream = [System.IO.File]::Open(
        $stagedUe4ssPath,
        [System.IO.FileMode]::Open,
        [System.IO.FileAccess]::Read,
        [System.IO.FileShare]::Read
    )
    $stagedSize = $pinnedUe4ssStream.Length

    # 直接对固定句柄计算 SHA256 并解析 Win64 PE/DLL 文件头，确保校验对象与后续交付副本严格同一份字节
    $sha256Alg = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hashBytes = $sha256Alg.ComputeHash($pinnedUe4ssStream)
    } finally {
        $sha256Alg.Dispose()
    }
    $stagedHash = ([System.BitConverter]::ToString($hashBytes) -replace '-', '').ToUpperInvariant()

    if ($unpatchedOfficialSha256 -and $stagedHash -eq $unpatchedOfficialSha256) {
        Write-Error "拒绝部署未修补的官方旧版 UE4SS.dll（$stagedHash，PolyHook2 仍使用共享普通堆页）！请先运行 scripts/build_ue4ss.ps1 编译隔离版。"
        exit 1
    }

    $isValidWin64Dll = $false
    if ($stagedSize -ge 0x100) {
        $pinnedUe4ssStream.Seek(0, [System.IO.SeekOrigin]::Begin) | Out-Null
        $br = New-Object System.IO.BinaryReader($pinnedUe4ssStream, [System.Text.Encoding]::ASCII, $true)
        try {
            $mz = $br.ReadUInt16()
            if ($mz -eq 0x5A4D) {
                $pinnedUe4ssStream.Seek(0x3C, [System.IO.SeekOrigin]::Begin) | Out-Null
                $peOff = $br.ReadInt32()
                if ($peOff -ge 0x40 -and ($peOff + 24) -le $stagedSize) {
                    $pinnedUe4ssStream.Seek($peOff, [System.IO.SeekOrigin]::Begin) | Out-Null
                    $peSig = $br.ReadUInt32()
                    $machine = $br.ReadUInt16()
                    $pinnedUe4ssStream.Seek(16, [System.IO.SeekOrigin]::Current) | Out-Null
                    $characteristics = $br.ReadUInt16()
                    if ($peSig -eq 0x00004550 -and $machine -eq 0x8664 -and (($characteristics -band 0x2000) -ne 0)) {
                        $isValidWin64Dll = $true
                    }
                }
            }
        } finally {
            $br.Dispose()
        }
    }
    if (-not $isValidWin64Dll) {
        Write-Error "拒绝部署非法文件：'$fullInputUe4ss' 不是有效的 64 位 Windows DLL（PE/AMD64/DLL 头校验失败）！"
        exit 1
    }
    if ($stagedSize -ne $expectedSize -or $stagedHash -ne $expectedSha256) {
        Write-Error "拒绝部署未通过验收记录的 UE4SS.dll！当前(size=$stagedSize, sha256=$stagedHash) 与清单(size=$expectedSize, sha256=$expectedSha256)不符。"
        exit 1
    }

    # 写入前核验目标游戏目录必备运行时依赖均存在（缺件时提前拒绝，避免半途覆写游戏目录或旧 ZIP）
    $requiredRuntimeFiles = @(
        (Join-Path $win64Dir 'dwmapi.dll'),
        (Join-Path $ue4ssDir 'UE4SS-settings.ini'),
        (Join-Path $ue4ssDir 'MemberVariableLayout.ini'),
        (Join-Path $ue4ssDir 'VTableLayout.ini'),
        (Join-Path $ue4ssDir 'LICENSE')
    )
    foreach ($reqFile in $requiredRuntimeFiles) {
        if (-not (Test-Path -LiteralPath $reqFile -PathType Leaf)) {
            Write-Error "目标游戏目录缺少必备运行文件: $reqFile（未对安装目录与已有 ZIP 做任何修改）"
            exit 1
        }
    }
    foreach ($reqDir in @((Join-Path $ue4ssDir 'Mods\shared'), (Join-Path $ue4ssDir 'Mods\Keybinds'))) {
        if (-not (Test-Path -LiteralPath $reqDir -PathType Container)) {
            Write-Error "目标游戏目录缺少必备运行目录: $reqDir（未对安装目录与已有 ZIP 做任何修改）"
            exit 1
        }
    }

    # 3. 自动探测本机 CMake（按 PATH -> vswhere 定位 VS 内置 CMake -> 兜底路径顺序查找）
    $cmake = (Get-Command cmake -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source)
    if (-not $cmake) {
        $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
        if (Test-Path -LiteralPath $vswhere -PathType Leaf) {
            $vsInst = & $vswhere -latest -products * -property installationPath
            if ($vsInst) {
                $cand = Join-Path $vsInst 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
                if (Test-Path -LiteralPath $cand -PathType Leaf) { $cmake = $cand }
            }
        }
    }
    if (-not $cmake) {
        $fallback = 'F:\Program Files\Microsoft Visual Studio\2022\BuildTools\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
        if (Test-Path -LiteralPath $fallback -PathType Leaf) { $cmake = $fallback }
    }
    if (-not $cmake) {
        Write-Error '未找到 cmake.exe，请安装 CMake 或 Visual Studio C++ 构建工具。'
        exit 1
    }

    # 4. 编译 DX12 / DX11 中文悬浮菜单 DLL（Release x64，静态链接 /MT）
    Write-Output '=== [1/4] 编译 GroundedQoLOverlay.dll (Release x64) ==='
    $overlaySrc = Join-Path $projRoot 'overlay'
    $overlayBld = Join-Path $overlaySrc 'build'
    if (-not (Test-Path -LiteralPath (Join-Path $overlayBld 'CMakeCache.txt') -PathType Leaf)) {
        & $cmake -S $overlaySrc -B $overlayBld -A x64
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    & $cmake --build $overlayBld --config Release --parallel
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $dllFile = Join-Path $overlayBld 'Release\GroundedQoLOverlay.dll'
    if (-not (Test-Path -LiteralPath $dllFile -PathType Leaf)) {
        Write-Error "未找到编译产物: $dllFile"
        exit 1
    }

    # 5. 从已校验的固定暂存副本部署隔离版 UE4SS.dll，以及 Lua 脚本与悬浮层 DLL 到本机游戏目录（保留已有 data/config.json 用户配置）
    Write-Output "=== [2/4] 部署隔离版 UE4SS.dll 与 GroundedQoL 到 $modDest ==="
    Copy-Item -LiteralPath $stagedUe4ssPath -Destination $targetUe4ssDll -Force
    Write-Output "  已从固定暂存副本部署隔离版 UE4SS.dll ($stagedHash)"

    New-Item -ItemType Directory -Force -Path (Join-Path $modDest 'Scripts') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $modDest 'data') | Out-Null

    # 清理目标脚本目录中的已移除旧脚本（如历史 mutation_coop.lua），防止残留进本机或分享包
    Get-ChildItem -Path (Join-Path $modDest 'Scripts') -Filter '*.lua' -ErrorAction SilentlyContinue | Where-Object {
        -not (Test-Path -LiteralPath (Join-Path $projRoot "lua\GroundedQoL\Scripts\$($_.Name)") -PathType Leaf)
    } | Remove-Item -Force -ErrorAction SilentlyContinue

    Copy-Item -Path (Join-Path $projRoot 'lua\GroundedQoL\Scripts\*') -Destination (Join-Path $modDest 'Scripts') -Force
    Copy-Item -LiteralPath $dllFile -Destination (Join-Path $modDest 'GroundedQoLOverlay.dll') -Force
    Copy-Item -LiteralPath $versionFile -Destination (Join-Path $modDest 'VERSION') -Force

    # 6. 更新 UE4SS mods.txt（禁用临时 SDK 探测脚本，仅启用 GroundedQoL 与内置 Keybinds）
    Write-Output '=== [3/4] 更新 UE4SS mods.txt ==='
    $modsTxt = @"
CheatManagerEnablerMod : 0
ConsoleCommandsMod : 0
ConsoleEnablerMod : 0
SplitScreenMod : 0
LineTraceMod : 0
BPML_GenericFunctions : 0
BPModLoaderMod : 0
GroundedSDKProbe : 0
GroundedQoL : 1

; Built-in keybinds, do not move up!
Keybinds : 1
"@
    Set-Content -LiteralPath (Join-Path $ue4ssDir 'Mods\mods.txt') -Value $modsTxt -Encoding UTF8

    # 7. 生成联机队友一键绿色分享包（与安装目录同取固定暂存副本，同目录生成临时 ZIP 后用 MoveFileExW 原子覆盖）
    Write-Output '=== [4/4] 生成联机队友分享绿色包 ==='
    New-Item -ItemType Directory -Force -Path $resolvedDistDir | Out-Null
    $stageDir = Join-Path $runTempDir 'GroundedQoL_Package'
    $zipPath = Join-Path $resolvedDistDir "GroundedQoL_v$appVersion.zip"
    $tmpZipPath = Join-Path $resolvedDistDir ".GroundedQoL_v$appVersion.tmp.zip"
    if (Test-Path -LiteralPath $tmpZipPath) { Remove-Item -Force -LiteralPath $tmpZipPath }
    New-Item -ItemType Directory -Force -Path (Join-Path $stageDir 'ue4ss\Mods\GroundedQoL\Scripts') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $stageDir 'ue4ss\Mods\GroundedQoL\data') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $stageDir 'ue4ss\Mods\shared') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $stageDir 'ue4ss\Mods\Keybinds') | Out-Null

    Copy-Item -LiteralPath (Join-Path $win64Dir 'dwmapi.dll') -Destination (Join-Path $stageDir 'dwmapi.dll') -Force
    Copy-Item -LiteralPath $stagedUe4ssPath -Destination (Join-Path $stageDir 'ue4ss\UE4SS.dll') -Force
    foreach ($f in @('UE4SS-settings.ini','MemberVariableLayout.ini','VTableLayout.ini','LICENSE')) {
        Copy-Item -LiteralPath (Join-Path $ue4ssDir $f) -Destination (Join-Path $stageDir "ue4ss\$f") -Force
    }
    Copy-Item -LiteralPath (Join-Path $ue4ssDir 'Mods\mods.txt') -Destination (Join-Path $stageDir 'ue4ss\Mods\mods.txt') -Force
    Copy-Item -Path (Join-Path $ue4ssDir 'Mods\shared\*') -Destination (Join-Path $stageDir 'ue4ss\Mods\shared') -Recurse -Force
    Copy-Item -Path (Join-Path $ue4ssDir 'Mods\Keybinds\*') -Destination (Join-Path $stageDir 'ue4ss\Mods\Keybinds') -Recurse -Force
    Copy-Item -Path (Join-Path $projRoot 'lua\GroundedQoL\Scripts\*') -Destination (Join-Path $stageDir 'ue4ss\Mods\GroundedQoL\Scripts') -Force
    Copy-Item -LiteralPath $dllFile -Destination (Join-Path $stageDir 'ue4ss\Mods\GroundedQoL\GroundedQoLOverlay.dll') -Force
    Copy-Item -LiteralPath $versionFile -Destination (Join-Path $stageDir 'ue4ss\Mods\GroundedQoL\VERSION') -Force

    # 生成随包附带的中文安装与联机快速说明
    $readme = @"
《禁闭求生 (Grounded)》体验增强工具箱 (GroundedQoL) 安装说明
============================================================

1. 解压本压缩包内全部文件（dwmapi.dll 和 ue4ss 文件夹）到你的 Steam 游戏目录：
   ...\steamapps\common\Grounded\Maine\Binaries\Win64\
   （与 Maine-Win64-Shipping.exe 放在同一目录）

2. 正常从 Steam 启动游戏即可。
   - 按 Insert 或 F8 打开 / 关闭中文 Mod 菜单
   - 菜单第一页支持调节堆叠/伤害/采集倍率、无材料建造与制作、死亡保护与一键找回背包，以及突变一键解锁并满阶（支持房主本人或全队在线玩家，随存档保存且不影响成就）
   - 按 M 打开游戏大地图自动显示乳牙、高级乳牙和追踪资源
   - 悬停 M 地图标点后按 G 键或 Ctrl+左键，放置原版路标

3. 联机提示：
   - 房主设置伤害倍率、采集入包与搬运倍率（普通物品 1 倍爆出、入包统一乘倍率）、无材料秒建、死亡背包保留、免除死亡耐久惩罚、一键找回全队背包、全队突变一键满阶、原版路标与原版扫描热区时全队生效（即使队友未装 Mod 或跨平台）。
   - 队友安装本包后，可与房主同步享受大堆叠、免费制作以及客机 M 地图独立追踪（主客机自由勾选追踪互不共享、乳牙全队共享同步），且不影响 Steam 成就。

4. 卸载方法：退出游戏后删除 Win64 目录下的 dwmapi.dll 与 ue4ss 文件夹。已经保存的突变进度不会因卸载而撤销。
"@
    Set-Content -LiteralPath (Join-Path $stageDir '安装说明.txt') -Value $readme -Encoding UTF8

    # 同目录生成临时 ZIP 后，使用 Win32 MoveFileExW(MOVEFILE_REPLACE_EXISTING) 同卷覆盖（绝不先删旧包）
    Compress-Archive -Path (Join-Path $stageDir '*') -DestinationPath $tmpZipPath -Force
    $replaced = [GqolWin32File]::MoveFileExW($tmpZipPath, $zipPath, [GqolWin32File]::MOVEFILE_REPLACE_EXISTING)
    if (-not $replaced) {
        $win32Err = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
        $errMsg = (New-Object System.ComponentModel.Win32Exception($win32Err)).Message
        Write-Error "原子替换分享包失败（Win32 错误 ${win32Err}: $errMsg），原有分享包保持未修改: $zipPath"
        exit 1
    }

    Write-Output "部署完成！"
    Write-Output "  游戏内 Mod 目录: $modDest"
    Write-Output "  隔离版 UE4SS   : $stagedHash"
    Write-Output "  联机分享绿色包 : $zipPath ($([math]::Round((Get-Item -LiteralPath $zipPath).Length / 1MB, 2)) MB)"
} finally {
    if ($pinnedUe4ssStream) {
        $pinnedUe4ssStream.Dispose()
    }
    if ($tmpZipPath -and (Test-Path -LiteralPath $tmpZipPath)) {
        Remove-Item -LiteralPath $tmpZipPath -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $runTempDir) {
        Remove-Item -LiteralPath $runTempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

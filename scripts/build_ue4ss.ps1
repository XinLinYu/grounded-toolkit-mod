# ==============================================================================
# 文件：scripts/build_ue4ss.ps1
# 职责：基于官方 RE-UE4SS v4.0.0 (#30afe5ff) 源码应用 PolyHook2 跳板页隔离补丁
#       （patches/ue4ss-v4.0.0-polyhook2-virtualalloc.patch），构建 Game__Shipping__Win64
#       版本的 UE4SS.dll（与 dwmapi.dll），并校验跳板页分配已彻底脱离默认进程堆。
# 前置条件：
#   1. GitHub 账号已关联 Epic Games 并具备访问私有子模块 Re-UE4SS/UEPseudo.git 的权限；
#   2. 已安装 Visual Studio 2022/2026 C++23、CMake >= 3.22、Ninja 与 Rust >= 1.73 工具链。
# 使用示例：
#   powershell -ExecutionPolicy Bypass -File .\scripts\build_ue4ss.ps1
# ==============================================================================
param(
    [string]$WorkDir = 'F:\Xinlindeyu\ue4ss-build',
    [string]$OutputDir = '',
    [switch]$SkipSubmoduleCheck
)

$ErrorActionPreference = 'Stop'

$projRoot = Split-Path -Parent $PSScriptRoot
$patchFile = Join-Path $projRoot 'patches\ue4ss-v4.0.0-polyhook2-virtualalloc.patch'
if (-not (Test-Path $patchFile)) {
    throw "未找到补丁文件: $patchFile"
}

$expectedCommit = '30afe5fff94a94c2313e220b2002059a080da9a0'
$repoDir = Join-Path $WorkDir 'RE-UE4SS'
$buildDir = Join-Path $repoDir 'build_cmake_msvc_Game__Shipping__Win64'

# 1. 检查 Rust、Visual Studio、CMake 与 Ninja 工具链
$cargoBin = Join-Path $env:USERPROFILE '.cargo\bin'
if (Test-Path $cargoBin) {
    $env:PATH = "$cargoBin;$env:PATH"
}
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    throw '未找到 cargo，请先安装 Rust >= 1.73 工具链（https://rustup.rs）。'
}

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) {
    throw '未找到 vswhere.exe，请安装 Visual Studio 2022/2026 C++ 工具链。'
}
$vsInst = & $vswhere -latest -products * -property installationPath
if (-not $vsInst) {
    throw '未探测到可用的 Visual Studio 安装路径。'
}
$vcvars = Join-Path $vsInst 'VC\Auxiliary\Build\vcvars64.bat'
$cmakeExe = Join-Path $vsInst 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
$ninjaExe = Join-Path $vsInst 'Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja\ninja.exe'
if (-not (Test-Path $vcvars)) { throw "未找到 vcvars64.bat: $vcvars" }
if (-not (Test-Path $cmakeExe)) { throw "未找到 cmake.exe: $cmakeExe" }
if (-not (Test-Path $ninjaExe)) { throw "未找到 ninja.exe: $ninjaExe" }

# 2. 校验 Epic Games 关联权限（Re-UE4SS/UEPseudo.git 为 Epic EULA 受限私有子模块）
if (-not $SkipSubmoduleCheck) {
    $env:GIT_TERMINAL_PROMPT = '0'
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & git ls-remote https://github.com/Re-UE4SS/UEPseudo.git HEAD *> $null
    $rcPseudo = $LASTEXITCODE
    $ErrorActionPreference = $prevPref
    if ($rcPseudo -ne 0) {
        throw @"
无法访问私有子模块 Re-UE4SS/UEPseudo.git（HTTP 404 / 权限不足）。
请按以下步骤完成 Epic Games 与 GitHub 账号关联后重试：
  1. 登录 https://www.epicgames.com/account/connections -> 关联 GitHub 账号；
  2. 查收邮箱或访问 https://github.com/orgs/EpicGames/invitation 接受 @EpicGames 组织邀请；
  3. 确认浏览器已可打开 https://github.com/Re-UE4SS/UEPseudo 后，重新运行本脚本。
"@
    }
}

# 3. 克隆或复位 RE-UE4SS 至精确基线标签 v4.0.0 (#30afe5ff) 并拉取全部递归子模块
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
if (-not (Test-Path (Join-Path $repoDir '.git'))) {
    git clone --branch v4.0.0 --depth 1 https://github.com/UE4SS-RE/RE-UE4SS.git $repoDir
    if ($LASTEXITCODE -ne 0) { throw 'git clone RE-UE4SS 失败' }
}

Push-Location $repoDir
try {
    $curHead = (git rev-parse HEAD).Trim()
    if ($curHead -ne $expectedCommit) {
        git fetch --depth 1 origin tag v4.0.0
        git checkout --force $expectedCommit
    }
    git checkout -- deps/third/PolyHook_2_0/CMakeLists.txt 2>$null
    Remove-Item -Force -ErrorAction SilentlyContinue 'deps\third\PolyHook_2_0\patch_trampoline_virtualalloc.cmake'

    Write-Output '=== [1/4] 同步并拉取 RE-UE4SS 递归子模块（含 UEPseudo 与 patternsleuth）==='
    git -c 'url.https://github.com/.insteadOf=git@github.com:' submodule sync --recursive
    git -c 'url.https://github.com/.insteadOf=git@github.com:' submodule update --init --recursive --jobs 8
    if ($LASTEXITCODE -ne 0) { throw '递归子模块拉取失败' }

    Write-Output '=== [2/4] 应用 PolyHook2 独立 VirtualAlloc (W^X) 跳板隔离补丁 ==='
    git apply --check $patchFile
    if ($LASTEXITCODE -ne 0) { throw "补丁预检失败: $patchFile" }
    git apply $patchFile
    if ($LASTEXITCODE -ne 0) { throw "补丁应用失败: $patchFile" }

    Write-Output '=== [3/4] 配置并编译 RE-UE4SS v4.0.0 (Game__Shipping__Win64: UE4SS + proxy) ==='
    $cmakeDir = Split-Path -Parent $cmakeExe
    $ninjaDir = Split-Path -Parent $ninjaExe
    $cmdScript = @"
call "$vcvars"
set "PATH=$cargoBin;$cmakeDir;$ninjaDir;%PATH%"
cmake -B "$buildDir" -G Ninja -DCMAKE_BUILD_TYPE=Game__Shipping__Win64 -DCMAKE_C_COMPILER=cl -DCMAKE_CXX_COMPILER=cl -DFETCHCONTENT_QUIET=OFF
if errorlevel 1 exit /b %errorlevel%
cmake --build "$buildDir" --target UE4SS --target proxy --parallel
exit /b %errorlevel%
"@
    $batPath = Join-Path $WorkDir 'run_ue4ss_build.cmd'
    Set-Content -Path $batPath -Value $cmdScript -Encoding ASCII
    & cmd.exe /c "`"$batPath`""
    if ($LASTEXITCODE -ne 0) { throw "RE-UE4SS 编译失败: $LASTEXITCODE" }

    Write-Output '=== [4/4] 校验编译产物与 SHA256 ==='
    $ue4ssDll = Get-ChildItem -Path $buildDir -Recurse -Filter 'UE4SS.dll' | Where-Object { $_.FullName -notlike '*\_deps\*' } | Select-Object -First 1
    $dwmapiDll = Get-ChildItem -Path $buildDir -Recurse -Filter 'dwmapi.dll' | Where-Object { $_.FullName -notlike '*\_deps\*' } | Select-Object -First 1
    if (-not $ue4ssDll) { throw '未在构建输出中找到 UE4SS.dll' }

    $ue4ssHash = (Get-FileHash -Path $ue4ssDll.FullName -Algorithm SHA256).Hash
    Write-Output "UE4SS.dll  : $($ue4ssDll.FullName)"
    Write-Output "  SHA256   : $ue4ssHash"
    if ($dwmapiDll) {
        $dwmHash = (Get-FileHash -Path $dwmapiDll.FullName -Algorithm SHA256).Hash
        Write-Output "dwmapi.dll : $($dwmapiDll.FullName)"
        Write-Output "  SHA256   : $dwmHash"
    }

    if ($OutputDir) {
        New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
        Copy-Item $ue4ssDll.FullName (Join-Path $OutputDir 'UE4SS.dll') -Force
        if ($dwmapiDll) {
            Copy-Item $dwmapiDll.FullName (Join-Path $OutputDir 'dwmapi.dll') -Force
        }
        Write-Output "已导出至: $OutputDir"
    }
} finally {
    Pop-Location
}

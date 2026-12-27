param([string]$Game = '', [switch]$Uninstall)
$ErrorActionPreference = 'Stop'
try {
    # 找游戏：Steam 安装位置 -> 所有游戏库
    if (-not $Game) {
        $steam = @(
            (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
            (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' -ErrorAction SilentlyContinue).InstallPath
        ) | Where-Object { $_ }
        $libs = @($steam)
        foreach ($s in $steam) {
            $vdf = Join-Path $s 'steamapps\libraryfolders.vdf'
            if (Test-Path -LiteralPath $vdf) {
                $text = Get-Content -LiteralPath $vdf -Raw -Encoding UTF8
                $libs += [regex]::Matches($text, '"path"\s+"([^"]+)"') | ForEach-Object { $_.Groups[1].Value -replace '\\\\', '\' }
            }
        }
        $Game = $libs | ForEach-Object { [IO.Path]::Combine($_, 'steamapps\common\GEARSMITH') } |
            Where-Object { Test-Path -LiteralPath (Join-Path $_ 'GEARSMITH.exe') } | Select-Object -First 1
    }
    while (-not $Game -or -not (Test-Path -LiteralPath (Join-Path $Game 'GEARSMITH.exe'))) {
        Write-Host '没有找到游戏。请在 Steam 里右键游戏 -> 管理 -> 浏览本地文件，把打开的文件夹路径粘贴到这里：'
        $Game = (Read-Host '游戏目录（直接回车取消）').Trim().Trim('"')
        if (-not $Game) { throw '已取消。' }
    }
    $override = Join-Path $Game 'override.cfg'
    $user = Join-Path $env:APPDATA 'Godot\app_userdata\GEARSMITH\forge_safety'
    $ours = (Test-Path -LiteralPath $override) -and (Select-String -LiteralPath $override -Pattern 'ForgeSafety' -Quiet)
    if ((Test-Path -LiteralPath $override) -and -not $ours) {
        throw "游戏目录里已有别的 mod 的 override.cfg，为免弄坏它，没有做任何改动：$override"
    }
    if ($Uninstall) {
        if ($ours) { Remove-Item -LiteralPath $override }
        foreach ($f in 'forge_safety.gd', 'forge_odds.gd', 'forge_odds_state.gd', 'forge_explain.gd', 'forge_fix.gd', 'config.cfg', 'odds.cfg') {
            $p = Join-Path $user $f
            if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p }
        }
        Write-Host '已卸载。' -ForegroundColor Green
    } else {
        New-Item -ItemType Directory -Force $user | Out-Null
        Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'mod') -Filter *.gd | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $user -Force }
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'mod\override.cfg') -Destination $override -Force
        Write-Host "安装好了，重启游戏生效。游戏目录：$Game" -ForegroundColor Green
    }
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}

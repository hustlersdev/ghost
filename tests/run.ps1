# Runs tools/guardrails.py, luacheck and then busted from the repository's root, using the LuaJIT, LuaRocks and rocks installed under
# C:\Claude\tools (or wherever GHOST_TOOLS points). Extra arguments go to busted, so
# .\tests\run.ps1 --filter=Codec runs only the matching specs.

$ErrorActionPreference = 'Stop'
$tools = $env:GHOST_TOOLS
if (-not $tools) { $tools = 'C:\Claude\tools' }
$root = Split-Path -Parent $PSScriptRoot

$env:PATH = "$tools\luajit;$tools\rocks\bin;$env:PATH"
$env:LUAROCKS_SYSCONFDIR = "$tools\luarocks"
$env:LUA_PATH = "$tools\rocks\share\lua\5.1\?.lua;$tools\rocks\share\lua\5.1\?\init.lua;;"
$env:LUA_CPATH = "$tools\rocks\lib\lua\5.1\?.dll;;"

Push-Location $root
try {
    Write-Host 'guardrails' -ForegroundColor Cyan
    & python tools/guardrails.py
    $guard = $LASTEXITCODE
    & python -m unittest discover -s tools -p "test_*.py"
    if ($LASTEXITCODE -ne 0) { $guard = 1 }

    Write-Host 'luacheck' -ForegroundColor Cyan
    & "$tools\rocks\bin\luacheck.bat" .
    $lint = $LASTEXITCODE

    Write-Host 'busted' -ForegroundColor Cyan
    & "$tools\rocks\bin\busted.bat" --config-file=tests/.busted @args
    $specs = $LASTEXITCODE
}
finally {
    Pop-Location
}

if ($guard -ne 0 -or $lint -ne 0 -or $specs -ne 0) {
    Write-Host "Failed: guardrails exit $guard, luacheck exit $lint, busted exit $specs" -ForegroundColor Red
    exit 1
}
Write-Host 'All checks passed' -ForegroundColor Green

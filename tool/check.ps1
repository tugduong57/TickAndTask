# Checks to run locally before opening or merging a PR.
# From anywhere in PowerShell:
#   powershell -ExecutionPolicy Bypass -File tool/check.ps1
$ErrorActionPreference = 'Continue'
$RepoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $RepoRoot

try {
    function Step($name, [scriptblock]$block) {
        Write-Host "== $name" -ForegroundColor Cyan
        $global:LASTEXITCODE = 0
        & $block
        if ($LASTEXITCODE -ne 0) {
            Write-Host "FAILED: $name" -ForegroundColor Red
            exit $LASTEXITCODE
        }
    }

    Step 'flutter pub get' { flutter pub get }
    Step 'build_runner (database code)' { dart run build_runner build }
    Step 'generated database code is committed' {
        git diff --exit-code lib/data/db/database.g.dart
    }
    Step 'flutter analyze' { flutter analyze }
    Step 'flutter analyze packages/tick_bubble' {
        flutter analyze packages/tick_bubble
    }
    Step 'flutter test' { flutter test }
    Write-Host 'All checks passed.' -ForegroundColor Green
} finally {
    Pop-Location
}

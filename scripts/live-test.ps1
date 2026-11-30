# plus: live LLM integration tests (tag 'live').
#
# Reads the disposable test provider from USER-scope env vars — the key is
# never stored in this file, the repo, or any log:
#   STREAKPLUS_LLM_BASE   e.g. https://openrouter.ai/api/v1
#   STREAKPLUS_LLM_MODEL  e.g. google/gemma-4-26b-a4b-it:free
#   STREAKPLUS_LLM_KEY    the API key
#
# Usage (from anywhere):
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/live-test.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts/live-test.ps1 test/plus/coach_live_test.dart
#
# Extra arguments are forwarded to `flutter test`.
$ErrorActionPreference = 'Stop'

foreach ($name in 'STREAKPLUS_LLM_BASE', 'STREAKPLUS_LLM_MODEL', 'STREAKPLUS_LLM_KEY') {
    $value = [Environment]::GetEnvironmentVariable($name, 'User')
    if ([string]::IsNullOrEmpty($value)) {
        Write-Error "$name is not set (User scope). Set it, then re-run."
        exit 1
    }
    [Environment]::SetEnvironmentVariable($name, $value, 'Process')
}

Set-Location (Join-Path $PSScriptRoot '..')
flutter test --tags live @args

$ErrorActionPreference = 'Stop'
trap {
    ('[' + (Get-Date -Format o) + '] ' + $_.Exception.ToString()) |
        Add-Content -LiteralPath (Join-Path $PSScriptRoot 'agent-error.log')
    exit 1
}
Add-Type -AssemblyName System.Security
$config = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'config.json') -Raw | ConvertFrom-Json
$encrypted = [Convert]::FromBase64String([string]$config.password)
$clear = [Security.Cryptography.ProtectedData]::Unprotect(
    $encrypted, $null, [Security.Cryptography.DataProtectionScope]::LocalMachine)
try { $env:HIK_ENROLLER_PASSWORD = [Text.Encoding]::UTF8.GetString($clear) }
finally { [Array]::Clear($clear, 0, $clear.Length) }
$env:HIK_ENROLLER_HOST = [string]$config.host
$env:HIK_ENROLLER_PORT = [string]$config.port
$env:HIK_ENROLLER_USER = [string]$config.user
$env:HIK_ENROLLER_ALLOWED_ORIGINS = [string]$config.allowedOrigins
$env:HIK_ENROLLER_LISTEN_ADDRESS = '127.0.0.1'
$env:HIK_ENROLLER_SDK_DIR = Join-Path $PSScriptRoot 'sdk'
try {
    $process = Start-Process -FilePath (Join-Path $PSScriptRoot 'HikEnrollerAgent.exe') `
        -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -Wait -PassThru `
        -RedirectStandardOutput (Join-Path $PSScriptRoot 'agent-output.log') `
        -RedirectStandardError (Join-Path $PSScriptRoot 'agent-error.log')
    exit $process.ExitCode
} finally { Remove-Item Env:HIK_ENROLLER_PASSWORD -ErrorAction SilentlyContinue }

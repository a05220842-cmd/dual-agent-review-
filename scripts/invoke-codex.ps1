<#
.SYNOPSIS
    Invoke OpenAI Codex CLI non-interactively for the dual-agent-review workflow.
.DESCRIPTION
    Resolves the local Codex CLI binary (PATH or ~/.codex/.sandbox-bin/codex.exe),
    verifies login status, feeds a UTF-8 prompt file via stdin, and writes Codex's
    final response to OutputFile via `-o`. Defaults to `-Sandbox read-only` so
    Codex cannot modify business files during reviews.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$RepoDir = (Get-Location).Path,

    [Parameter(Mandatory = $false)]
    [string]$PromptFile,

    [Parameter(Mandatory = $false)]
    [string]$OutputFile,

    [Parameter(Mandatory = $false)]
    [ValidateSet('read-only', 'workspace-write')]
    [string]$Sandbox = 'read-only',

    [Parameter(Mandatory = $false)]
    [string]$Model = '',

    [Parameter(Mandatory = $false)]
    [switch]$KeepSession,

    [Parameter(Mandatory = $false)]
    [switch]$SkipGitCheck,

    [Parameter(Mandatory = $false)]
    [switch]$CheckOnly
)

$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = $utf8NoBom
[Console]::InputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom

function Resolve-CodexRunner {
    # 1. Native codex.exe directly on PATH
    $exeCmd = Get-Command codex.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($exeCmd -and $exeCmd.Source) {
        return @{ FileName = $exeCmd.Source; PrefixArgs = @(); Display = $exeCmd.Source }
    }

    # 2. Global npm installation (run node.exe + codex.js directly to avoid .ps1/.cmd shim issues)
    $cmdShim = Get-Command codex.cmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmdShim -and $cmdShim.Source) {
        $npmDir = Split-Path -Parent $cmdShim.Source
        $codexJs = Join-Path $npmDir 'node_modules\@openai\codex\bin\codex.js'
        $nodeCmd = Get-Command node.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ((Test-Path -LiteralPath $codexJs) -and $nodeCmd -and $nodeCmd.Source) {
            return @{ FileName = $nodeCmd.Source; PrefixArgs = @($codexJs); Display = $cmdShim.Source }
        }
        return @{ FileName = $env:ComSpec; PrefixArgs = @('/d', '/c', $cmdShim.Source); Display = $cmdShim.Source }
    }

    # 3. Codex Desktop App bundled binary fallback
    $fallback = Join-Path $env:USERPROFILE '.codex\.sandbox-bin\codex.exe'
    if (Test-Path -LiteralPath $fallback) {
        return @{ FileName = $fallback; PrefixArgs = @(); Display = $fallback }
    }

    return $null
}

function Quote-Arg([string]$Value) {
    if ($Value -match '[\s"]') {
        return '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
    }
    return $Value
}

$runner = Resolve-CodexRunner
if (-not $runner) {
    Write-Output "CODEX_STATUS=NOT_FOUND"
    [Console]::Error.WriteLine("CODEX_NOT_FOUND: Could not find 'codex' on PATH or at '$env:USERPROFILE\.codex\.sandbox-bin\codex.exe'. Install with 'npm install -g @openai/codex' or install the OpenAI Codex app.")
    exit 10
}

$codexDisplay = $runner.Display

# Inspect ~/.codex/config.toml (or $CODEX_HOME/config.toml) for custom provider settings
$codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE '.codex' }
$configTomlPath = Join-Path $codexHome 'config.toml'
$usesCustomNoOpenAIAuth = $false
$configuredProvider = ''
$configuredModel = ''
$configuredEffort = ''

if (Test-Path -LiteralPath $configTomlPath) {
    $cfgLines = Get-Content -LiteralPath $configTomlPath -ErrorAction SilentlyContinue
    $currentSection = ''
    foreach ($line in $cfgLines) {
        if ($line -match '^\s*\[([^\]]+)\]') {
            $currentSection = $Matches[1].Trim()
            continue
        }
        if ($currentSection -eq '') {
            if ($line -match '^\s*model_provider\s*=\s*"([^"]+)"') { $configuredProvider = $Matches[1] }
            elseif ($line -match '^\s*model\s*=\s*"([^"]+)"') { $configuredModel = $Matches[1] }
            elseif ($line -match '^\s*model_reasoning_effort\s*=\s*"([^"]+)"') { $configuredEffort = $Matches[1] }
        }
        elseif ($configuredProvider -and $currentSection -eq "model_providers.$configuredProvider") {
            if ($line -match '^\s*requires_openai_auth\s*=\s*false\b') {
                $usesCustomNoOpenAIAuth = $true
            }
        }
    }
}

$authInfo = ''
if ($usesCustomNoOpenAIAuth) {
    $authInfo = "custom provider '$configuredProvider' (requires_openai_auth = false)"
}
elseif ($env:OPENAI_API_KEY) {
    $authInfo = 'OPENAI_API_KEY environment variable'
}
else {
    # Check OpenAI OAuth login status (fast, local, zero tokens)
    $loginArgs = @($runner.PrefixArgs) + @('login', 'status')
    $loginPsi = New-Object System.Diagnostics.ProcessStartInfo
    $loginPsi.FileName = $runner.FileName
    $loginPsi.Arguments = (($loginArgs | ForEach-Object { Quote-Arg $_ }) -join ' ')
    $loginPsi.UseShellExecute = $false
    $loginPsi.RedirectStandardOutput = $true
    $loginPsi.RedirectStandardError = $true
    $loginPsi.StandardOutputEncoding = $utf8NoBom
    $loginPsi.StandardErrorEncoding = $utf8NoBom
    $loginPsi.CreateNoWindow = $true
    $loginProc = [System.Diagnostics.Process]::Start($loginPsi)
    $loginOutTask = $loginProc.StandardOutput.ReadToEndAsync()
    $loginErrTask = $loginProc.StandardError.ReadToEndAsync()
    $loginProc.WaitForExit()
    $loginCombined = ($loginOutTask.GetAwaiter().GetResult() + "`n" + $loginErrTask.GetAwaiter().GetResult()).Trim()

    if ($loginProc.ExitCode -ne 0 -or $loginCombined -match 'Not logged in') {
        Write-Output "CODEX_BIN=$codexDisplay"
        Write-Output "CODEX_STATUS=NOT_LOGGED_IN"
        [Console]::Error.WriteLine("CODEX_NOT_LOGGED_IN: Codex CLI is not authenticated. Run 'codex login' in a terminal once (or configure a custom provider in config.toml) to enable Auto Mode.")
        exit 11
    }
    $authInfo = $loginCombined
}

if ($CheckOnly) {
    Write-Output "CODEX_BIN=$codexDisplay"
    Write-Output "CODEX_STATUS=READY"
    Write-Output "AUTH_MODE=$authInfo"
    if ($configuredModel) { Write-Output "DEFAULT_MODEL=$configuredModel" }
    if ($configuredEffort) { Write-Output "DEFAULT_REASONING_EFFORT=$configuredEffort" }
    exit 0
}

if (-not $PromptFile -or -not (Test-Path -LiteralPath $PromptFile)) {
    [Console]::Error.WriteLine("PROMPT_FILE_MISSING: Provide an existing -PromptFile path.")
    exit 12
}
if (-not $OutputFile) {
    [Console]::Error.WriteLine("OUTPUT_FILE_MISSING: Provide -OutputFile path.")
    exit 13
}

$resolvedRepo = (Resolve-Path -LiteralPath $RepoDir).Path
$resolvedPrompt = (Resolve-Path -LiteralPath $PromptFile).Path
$outputDir = Split-Path -Parent $OutputFile
if ($outputDir -and -not (Test-Path -LiteralPath $outputDir)) {
    New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
}
if (-not [System.IO.Path]::IsPathRooted($OutputFile)) {
    $OutputFile = Join-Path $resolvedRepo $OutputFile
}

$argsList = New-Object System.Collections.Generic.List[string]
foreach ($p in $runner.PrefixArgs) {
    $argsList.Add($p)
}
$argsList.Add('exec')
$argsList.Add('-s')
$argsList.Add($Sandbox)
$argsList.Add('-C')
$argsList.Add($resolvedRepo)
$argsList.Add('-o')
$argsList.Add($OutputFile)
$argsList.Add('--color')
$argsList.Add('never')

if (-not $KeepSession) {
    $argsList.Add('--ephemeral')
}
if ($SkipGitCheck) {
    $argsList.Add('--skip-git-repo-check')
}
if ($Model) {
    $argsList.Add('-m')
    $argsList.Add($Model)
}
# '-' tells codex exec to read the prompt cleanly from stdin
$argsList.Add('-')

$joinedArgs = ($argsList | ForEach-Object { Quote-Arg $_ }) -join ' '

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $runner.FileName
$psi.Arguments = $joinedArgs
$psi.WorkingDirectory = $resolvedRepo
$psi.UseShellExecute = $false
$psi.RedirectStandardInput = $true
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.StandardOutputEncoding = $utf8NoBom
$psi.StandardErrorEncoding = $utf8NoBom
$psi.CreateNoWindow = $true

$proc = [System.Diagnostics.Process]::Start($psi)

# Feed exact UTF-8 prompt bytes to stdin, then close stdin
$promptBytes = [System.IO.File]::ReadAllBytes($resolvedPrompt)
$proc.StandardInput.BaseStream.Write($promptBytes, 0, $promptBytes.Length)
$proc.StandardInput.BaseStream.Flush()
$proc.StandardInput.Close()

# Read stdout & stderr asynchronously to prevent pipe deadlocks
$stdoutTask = $proc.StandardOutput.ReadToEndAsync()
$stderrTask = $proc.StandardError.ReadToEndAsync()
$proc.WaitForExit()

$stdoutText = $stdoutTask.GetAwaiter().GetResult()
$stderrText = $stderrTask.GetAwaiter().GetResult()

if ($proc.ExitCode -ne 0) {
    if ($stderrText) { Write-Output "STDERR:`n$stderrText" }
    if ($stdoutText) { Write-Output "STDOUT:`n$stdoutText" }
    [Console]::Error.WriteLine("CODEX_EXEC_FAILED: Codex exited with code $($proc.ExitCode).")
    exit $proc.ExitCode
}

if (-not (Test-Path -LiteralPath $OutputFile)) {
    # Fallback: persist stdout if -o was not written
    [System.IO.File]::WriteAllText($OutputFile, $stdoutText, $utf8NoBom)
}

Write-Output "CODEX_EXEC_OK"
Write-Output "OUTPUT_FILE=$OutputFile"
exit 0

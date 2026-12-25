<#
.SYNOPSIS
    Best-effort Windows PowerShell installer for Zed Blood.

.DESCRIPTION
    Installs, updates, checks, verifies, or removes the Blood language extension
    for the Zed editor on Windows. Compatible with Windows PowerShell 5.1 and
    PowerShell 7+.

    If `blood` is on PATH and builds cleanly on Windows, this script delegates to
    the native `zed-blood.exe` CLI; otherwise it falls back to pure PowerShell.
    If compiling `blood.wasm` locally is unavailable, it points directly to Zed's
    built-in "zed: install dev extension" workflow (which downloads wasi-sdk).

.EXAMPLE
    .\install.ps1
    .\install.ps1 -Status
    .\install.ps1 -Verify
    .\install.ps1 -Uninstall
    .\install.ps1 -GrammarWasm C:\path\to\blood.wasm
#>
[CmdletBinding()]
param(
    [switch]$Uninstall,
    [switch]$Status,
    [switch]$Verify,
    [string]$ZedDir = "",
    [string]$GrammarWasm = "",
    [switch]$Dev,
    [switch]$Standard,
    [switch]$NoCli,
    [switch]$Help
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

$QueryBits = [ordered]@{
    "highlights.scm"  = 1
    "brackets.scm"    = 2
    "outline.scm"     = 4
    "indents.scm"     = 8
    "injections.scm"  = 16
    "overrides.scm"   = 32
    "redactions.scm"  = 64
    "runnables.scm"   = 128
    "debugger.scm"    = 256
    "textobjects.scm" = 512
}

$ExpectedLanguageFiles = @(
    "config.toml",
    "highlights.scm",
    "brackets.scm",
    "indents.scm",
    "outline.scm",
    "overrides.scm",
    "textobjects.scm",
    "runnables.scm",
    "tasks.json"
)

function Show-Usage {
    @"
Usage: .\install.ps1 [OPTIONS]

Options:
  -Uninstall           Remove the Blood extension from Zed
  -Status              Show installation status in Zed
  -Verify              Verify extension manifest and language files
  -ZedDir DIR          Override Zed extensions directory (default: %LOCALAPPDATA%\Zed\extensions)
  -GrammarWasm FILE    Use a prebuilt blood.wasm instead of compiling tree-sitter-blood
  -Dev                 Register as a dev extension in index.json (default; prevents registry overwrites)
  -Standard            Register as a standard extension in index.json
  -NoCli               Skip installing zed-blood.exe into %LOCALAPPDATA%\Programs\ZedBlood\bin
  -Help                Show this help message
"@ | Write-Host
}

if ($Help) {
    Show-Usage
    exit 0
}

$Action = "install"
if ($Uninstall) {
    $Action = "uninstall"
} elseif ($Status) {
    $Action = "status"
} elseif ($Verify) {
    $Action = "verify"
}

$Mode = "dev"
if ($Standard -and -not $Dev) {
    $Mode = "standard"
}

function Resolve-ZedExtensionsDir {
    param([string]$OverrideDir)
    if (-not [string]::IsNullOrWhiteSpace($OverrideDir)) {
        return [System.IO.Path]::GetFullPath($OverrideDir)
    }
    if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        return (Join-Path $env:LOCALAPPDATA "Zed\extensions")
    }
    if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) {
        return (Join-Path $env:USERPROFILE "AppData\Local\Zed\extensions")
    }
    throw "LOCALAPPDATA is unset; pass -ZedDir explicitly."
}

function Resolve-CacheDir {
    if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        return (Join-Path $env:LOCALAPPDATA "zed-blood")
    }
    if (-not [string]::IsNullOrWhiteSpace($env:TEMP)) {
        return (Join-Path $env:TEMP "zed-blood-cache")
    }
    return (Join-Path $ScriptDir ".cache")
}

function Write-Utf8NoBom {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )
    $parent = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($parent) -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $tmp = "$Path.tmp.$PID"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($tmp, $Content, $utf8NoBom)
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Read-ExtensionManifest {
    param([string]$ManifestPath)
    if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
        throw "extension.toml not found at $ManifestPath"
    }
    $section = ""
    $data = @{
        id             = ""
        name           = ""
        version        = ""
        schema_version = 0
        description    = ""
        repository     = ""
        authors        = @("Gerard Lesan", "Anomaly")
        grammar_repo   = ""
        grammar_rev    = ""
    }
    $lines = Get-Content -LiteralPath $ManifestPath -Encoding UTF8
    foreach ($raw in $lines) {
        $line = $raw.Trim()
        if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith("#")) {
            continue
        }
        if ($line.StartsWith("[") -and $line.EndsWith("]")) {
            $section = $line.Substring(1, $line.Length - 2).Trim()
            continue
        }
        $eq = $line.IndexOf("=")
        if ($eq -le 0) {
            continue
        }
        $k = $line.Substring(0, $eq).Trim()
        $v = $line.Substring($eq + 1).Trim()
        if ($section -eq "") {
            if ($k -eq "schema_version") {
                $parsed = 0
                if ([int]::TryParse($v, [ref]$parsed)) {
                    $data.schema_version = $parsed
                }
            } elseif ($k -eq "authors") {
                $authorMatches = [regex]::Matches($v, '"([^"]*)"')
                if ($authorMatches.Count -gt 0) {
                    $list = New-Object System.Collections.Generic.List[string]
                    foreach ($m in $authorMatches) {
                        $list.Add($m.Groups[1].Value)
                    }
                    $data.authors = $list.ToArray()
                }
            } elseif ($v.Length -ge 2 -and $v.StartsWith('"') -and $v.EndsWith('"')) {
                $unq = $v.Substring(1, $v.Length - 2)
                if ($data.ContainsKey($k)) {
                    $data[$k] = $unq
                }
            }
        } elseif ($section -eq "grammars.blood") {
            if ($v.Length -ge 2 -and $v.StartsWith('"') -and $v.EndsWith('"')) {
                $unq = $v.Substring(1, $v.Length - 2)
                if ($k -eq "repository") { $data.grammar_repo = $unq }
                if ($k -eq "rev") { $data.grammar_rev = $unq }
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($data.id) -or [string]::IsNullOrWhiteSpace($data.name) -or [string]::IsNullOrWhiteSpace($data.version)) {
        throw "extension.toml is missing required id, name, or version fields."
    }
    if ($data.schema_version -le 0) {
        throw "extension.toml has missing or invalid schema_version."
    }
    if ([string]::IsNullOrWhiteSpace($data.grammar_repo) -or $data.grammar_rev.Length -ne 40) {
        throw "extension.toml has invalid [grammars.blood] repository or 40-char rev."
    }
    return $data
}

function Get-QueryMask {
    param([string[]]$FileNames)
    $bits = 0
    foreach ($name in $FileNames) {
        if ($QueryBits.Contains($name)) {
            $bits = $bits -bor [int]$QueryBits[$name]
        }
    }
    return $bits
}

function Ensure-JsonObjectProperty {
    param(
        [Parameter(Mandatory = $true)]$Parent,
        [Parameter(Mandatory = $true)][string]$Name
    )
    $prop = $Parent.PSObject.Properties[$Name]
    if ($null -eq $prop -or $null -eq $prop.Value) {
        $empty = New-Object PSObject
        $Parent | Add-Member -NotePropertyName $Name -NotePropertyValue $empty -Force
        return $empty
    }
    return $prop.Value
}

function Set-JsonProperty {
    param(
        [Parameter(Mandatory = $true)]$Parent,
        [Parameter(Mandatory = $true)][string]$Name,
        $Value
    )
    $Parent | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
}

function Remove-JsonProperty {
    param(
        [Parameter(Mandatory = $true)]$Parent,
        [Parameter(Mandatory = $true)][string]$Name
    )
    if ($null -ne $Parent -and $null -ne $Parent.PSObject.Properties[$Name]) {
        $Parent.PSObject.Properties.Remove($Name)
    }
}

function Read-ZedIndex {
    param([string]$IndexPath)
    if (Test-Path -LiteralPath $IndexPath -PathType Leaf) {
        $raw = [System.IO.File]::ReadAllText($IndexPath, [System.Text.Encoding]::UTF8)
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            return ($raw | ConvertFrom-Json)
        }
    }
    return [PSCustomObject]@{
        extensions  = (New-Object PSObject)
        themes      = (New-Object PSObject)
        icon_themes = (New-Object PSObject)
        languages   = (New-Object PSObject)
    }
}

function Try-RunWithBloodCli {
    $bloodCmd = Get-Command blood -ErrorAction SilentlyContinue
    if ($null -eq $bloodCmd) {
        return $false
    }

    $binPath = if (-not $NoCli -and -not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        Join-Path $env:LOCALAPPDATA "Programs\ZedBlood\bin\zed-blood.exe"
    } else {
        Join-Path (Resolve-CacheDir) "zed-blood.exe"
    }
    $binDir = Split-Path -Parent $binPath
    if (-not (Test-Path -LiteralPath $binDir)) {
        New-Item -ItemType Directory -Path $binDir -Force | Out-Null
    }

    Push-Location $ScriptDir
    try {
        & $bloodCmd.Source build --release -o $binPath | Out-Host
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $binPath -PathType Leaf)) {
            Write-Warning "Native Blood build did not complete on this Windows toolchain; falling back to pure PowerShell."
            return $false
        }
    } catch {
        Write-Warning "Native Blood build failed ($($_.Exception.Message)); falling back to pure PowerShell."
        return $false
    } finally {
        Pop-Location
    }

    $cliArgs = New-Object System.Collections.Generic.List[string]
    $cliArgs.Add($Action)
    switch ($Action) {
        "install" {
            $cliArgs.Add("--source")
            $cliArgs.Add($ScriptDir)
            $cliArgs.Add("--$Mode")
            if (-not [string]::IsNullOrWhiteSpace($ZedDir)) {
                $cliArgs.Add("--zed-dir")
                $cliArgs.Add($ZedDir)
            }
            if (-not [string]::IsNullOrWhiteSpace($GrammarWasm)) {
                $cliArgs.Add("--grammar-wasm")
                $cliArgs.Add($GrammarWasm)
            }
        }
        "uninstall" {
            if (-not [string]::IsNullOrWhiteSpace($ZedDir)) {
                $cliArgs.Add("--zed-dir")
                $cliArgs.Add($ZedDir)
            }
        }
        "status" {
            if (-not [string]::IsNullOrWhiteSpace($ZedDir)) {
                $cliArgs.Add("--zed-dir")
                $cliArgs.Add($ZedDir)
            }
        }
        "verify" {
            $cliArgs.Add("--source")
            $cliArgs.Add($ScriptDir)
        }
    }

    & $binPath @($cliArgs.ToArray())
    exit $LASTEXITCODE
}

function Build-GrammarWasm {
    param(
        [hashtable]$Manifest,
        [string]$ExplicitWasm
    )
    if (-not [string]::IsNullOrWhiteSpace($ExplicitWasm)) {
        $resolved = [System.IO.Path]::GetFullPath($ExplicitWasm)
        if (-not (Test-Path -LiteralPath $resolved -PathType Leaf)) {
            throw "Specified -GrammarWasm file not found: $resolved"
        }
        return $resolved
    }

    $buildRoot = Join-Path (Resolve-CacheDir) ("grammar-" + $Manifest.grammar_rev)
    $cachedWasm = Join-Path $buildRoot "blood.wasm"
    if (Test-Path -LiteralPath $cachedWasm -PathType Leaf) {
        return $cachedWasm
    }

    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
    $tsCmd = Get-Command tree-sitter -ErrorAction SilentlyContinue
    $npxCmd = Get-Command npx -ErrorAction SilentlyContinue
    if ($null -eq $gitCmd -or ($null -eq $tsCmd -and $null -eq $npxCmd)) {
        Write-Host ""
        Write-Warning "Cannot compile blood.wasm automatically (requires 'git' and 'tree-sitter' or 'npx' on PATH)."
        Write-Host "Best-effort alternatives on Windows:"
        Write-Host "  1. Recommended: open Zed, run 'zed: install dev extension', and select:"
        Write-Host "       $ScriptDir"
        Write-Host "     (Zed automatically downloads wasi-sdk and compiles blood.wasm.)"
        Write-Host "  2. Install tree-sitter CLI (e.g. 'cargo install tree-sitter-cli' or 'npm i -g tree-sitter-cli') and re-run .\install.ps1."
        Write-Host "  3. Pass a prebuilt grammar: .\install.ps1 -GrammarWasm C:\path\to\blood.wasm"
        exit 1
    }

    New-Item -ItemType Directory -Path $buildRoot -Force | Out-Null
    $repoDir = Join-Path $buildRoot "src"
    if (-not (Test-Path -LiteralPath $repoDir)) {
        & $gitCmd.Source clone --depth 1 $Manifest.grammar_repo $repoDir | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "git clone failed for $($Manifest.grammar_repo)" }
    }
    & $gitCmd.Source -C $repoDir fetch --depth 1 origin $Manifest.grammar_rev | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "git fetch failed for $($Manifest.grammar_rev)" }
    & $gitCmd.Source -C $repoDir checkout --force $Manifest.grammar_rev | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "git checkout failed for $($Manifest.grammar_rev)" }

    Push-Location $repoDir
    try {
        if ($null -ne $tsCmd) {
            & $tsCmd.Source build --wasm -o $cachedWasm | Out-Host
        } else {
            & $npxCmd.Source --yes tree-sitter-cli build --wasm -o $cachedWasm | Out-Host
        }
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $cachedWasm -PathType Leaf)) {
            Write-Warning "tree-sitter WASM build failed on this host."
            Write-Host "Fallback: open Zed, run 'zed: install dev extension', and select:"
            Write-Host "  $ScriptDir"
            exit 1
        }
    } finally {
        Pop-Location
    }

    return $cachedWasm
}

# Attempt native Blood CLI first; fall back cleanly to pure PowerShell on Windows.
if (Try-RunWithBloodCli) {
    exit 0
}

$ManifestPath = Join-Path $ScriptDir "extension.toml"
$LangSrcDir = Join-Path $ScriptDir "languages\blood"
$Manifest = Read-ExtensionManifest -ManifestPath $ManifestPath

if (-not (Test-Path -LiteralPath $LangSrcDir -PathType Container)) {
    throw "Missing languages\blood directory at $LangSrcDir"
}

$PresentLangFiles = @(Get-ChildItem -LiteralPath $LangSrcDir -File | Sort-Object Name | ForEach-Object { $_.Name })
$QueryMask = Get-QueryMask -FileNames $PresentLangFiles

if ($Action -eq "verify") {
    $issues = New-Object System.Collections.Generic.List[string]
    foreach ($req in $ExpectedLanguageFiles) {
        if ($PresentLangFiles -notcontains $req) {
            $issues.Add("missing languages\blood\$req")
        }
    }
    $cfgPath = Join-Path $LangSrcDir "config.toml"
    if (Test-Path -LiteralPath $cfgPath -PathType Leaf) {
        $cfgText = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::UTF8)
        if ($cfgText -notmatch 'name\s*=\s*"Blood"') { $issues.Add('config.toml missing name = "Blood"') }
        if ($cfgText -notmatch 'grammar\s*=\s*"blood"') { $issues.Add('config.toml missing grammar = "blood"') }
        if ($cfgText -notmatch '"blood"') { $issues.Add('config.toml path_suffixes missing "blood"') }
    }
    if (($QueryMask -band 1) -eq 0) {
        $issues.Add("highlights.scm bit missing from query mask")
    }
    if ($issues.Count -gt 0) {
        foreach ($iss in $issues) {
            Write-Error $iss
        }
        exit 1
    }
    Write-Host "ok: verified extension at $ScriptDir (query_files=$QueryMask)"
    exit 0
}

$TargetZedDir = Resolve-ZedExtensionsDir -OverrideDir $ZedDir
$InstallRoot = Join-Path (Join-Path $TargetZedDir "installed") $Manifest.id
$IndexPath = Join-Path $TargetZedDir "index.json"

if ($Action -eq "status") {
    $idx = Read-ZedIndex -IndexPath $IndexPath
    $exts = Ensure-JsonObjectProperty -Parent $idx -Name "extensions"
    $langs = Ensure-JsonObjectProperty -Parent $idx -Name "languages"
    $extProp = $exts.PSObject.Properties[$Manifest.id]
    $wasmPresent = Test-Path -LiteralPath (Join-Path $InstallRoot "grammars\blood.wasm") -PathType Leaf
    if ($null -ne $extProp -and $null -ne $extProp.Value) {
        $entry = $extProp.Value
        $modeLabel = if ($entry.dev) { "dev" } else { "standard" }
        $ver = $entry.manifest.version
        $qBits = 0
        $langProp = $langs.PSObject.Properties["Blood"]
        if ($null -ne $langProp -and $null -ne $langProp.Value -and $null -ne $langProp.Value.query_files) {
            $qBits = [int]$langProp.Value.query_files
        }
        $wasmLabel = if ($wasmPresent) { "blood.wasm present" } else { "missing" }
        Write-Host "installed: Blood $ver ($modeLabel)"
        Write-Host "  dir:         $InstallRoot"
        Write-Host "  grammar:     $wasmLabel"
        Write-Host "  query_files: $qBits"
        exit 0
    }
    Write-Host "not installed in $TargetZedDir"
    exit 1
}

if ($Action -eq "uninstall") {
    $existed = Test-Path -LiteralPath $InstallRoot
    if ($existed) {
        Remove-Item -LiteralPath $InstallRoot -Recurse -Force
    }
    if (Test-Path -LiteralPath $IndexPath -PathType Leaf) {
        $idx = Read-ZedIndex -IndexPath $IndexPath
        $exts = Ensure-JsonObjectProperty -Parent $idx -Name "extensions"
        $langs = Ensure-JsonObjectProperty -Parent $idx -Name "languages"
        Remove-JsonProperty -Parent $exts -Name $Manifest.id
        Remove-JsonProperty -Parent $langs -Name "Blood"
        $json = ($idx | ConvertTo-Json -Depth 16) + "`n"
        Write-Utf8NoBom -Path $IndexPath -Content $json
    }
    if ($existed) {
        Write-Host "removed Blood extension from $TargetZedDir"
    } else {
        Write-Host "Blood extension was not installed in $TargetZedDir"
    }
    exit 0
}

# Install
$WasmSource = Build-GrammarWasm -Manifest $Manifest -ExplicitWasm $GrammarWasm
$InstallLangDir = Join-Path $InstallRoot "languages\blood"
$InstallGrammarsDir = Join-Path $InstallRoot "grammars"
New-Item -ItemType Directory -Path $InstallLangDir -Force | Out-Null
New-Item -ItemType Directory -Path $InstallGrammarsDir -Force | Out-Null

Copy-Item -LiteralPath $ManifestPath -Destination (Join-Path $InstallRoot "extension.toml") -Force
foreach ($fileName in $PresentLangFiles) {
    Copy-Item -LiteralPath (Join-Path $LangSrcDir $fileName) -Destination (Join-Path $InstallLangDir $fileName) -Force
}
Copy-Item -LiteralPath $WasmSource -Destination (Join-Path $InstallGrammarsDir "blood.wasm") -Force

$idx = Read-ZedIndex -IndexPath $IndexPath
$exts = Ensure-JsonObjectProperty -Parent $idx -Name "extensions"
$null = Ensure-JsonObjectProperty -Parent $idx -Name "themes"
$null = Ensure-JsonObjectProperty -Parent $idx -Name "icon_themes"
$langs = Ensure-JsonObjectProperty -Parent $idx -Name "languages"

$extEntry = [ordered]@{
    manifest = [ordered]@{
        id               = $Manifest.id
        name             = $Manifest.name
        version          = $Manifest.version
        schema_version   = [int]$Manifest.schema_version
        description      = $Manifest.description
        repository       = $Manifest.repository
        authors          = [string[]]@($Manifest.authors)
        lib              = [ordered]@{ kind = $null; version = $null }
        themes           = @()
        icon_themes      = @()
        languages        = [string[]]@("languages/blood")
        grammars         = [ordered]@{
            blood = [ordered]@{
                repository = $Manifest.grammar_repo
                rev        = $Manifest.grammar_rev
                path       = $null
            }
        }
        language_servers = [ordered]@{}
        context_servers  = [ordered]@{}
        slash_commands   = [ordered]@{}
        snippets         = $null
        capabilities     = @()
    }
    dev      = ($Mode -eq "dev")
}

$langEntry = [ordered]@{
    extension   = $Manifest.id
    path        = "languages/blood"
    matcher     = [ordered]@{
        path_suffixes      = [string[]]@("blood")
        first_line_pattern = $null
        modeline_aliases   = @()
    }
    hidden      = $false
    grammar     = "blood"
    query_files = [int]$QueryMask
}

Set-JsonProperty -Parent $exts -Name $Manifest.id -Value $extEntry
Set-JsonProperty -Parent $langs -Name "Blood" -Value $langEntry

$json = ($idx | ConvertTo-Json -Depth 16) + "`n"
Write-Utf8NoBom -Path $IndexPath -Content $json

Write-Host "installed Blood $($Manifest.version) into $InstallRoot (query_files=$QueryMask)"
Write-Host "restart Zed (or reload extensions) to activate Blood syntax highlighting."

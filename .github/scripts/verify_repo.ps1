[CmdletBinding()]
param(
    [string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
)

$ErrorActionPreference = "Stop"
$failures = New-Object System.Collections.Generic.List[string]

function Add-Failure([string]$Message) {
    $failures.Add($Message)
    Write-Host "::error::$Message"
}

Write-Host "Checking repository at $RepoRoot"

# 1. Check required files exist
$requiredFiles = @(
    "README.md",
    "LICENSE",
    "CHANGELOG.md",
    "assets\FarLoneSails.ico",
    "scripts\FarLoneSails.asl",
    "config\FarLoneSails.lsl",
    "config\FAR Lone Sails - Any% [Post Speed Patch].lss"
)
foreach ($rel in $requiredFiles) {
    $full = Join-Path $RepoRoot $rel
    if (-not (Test-Path -LiteralPath $full)) {
        Add-Failure "Missing required file: $rel"
    }
}

# 2. Validate .lss files (XML validity, hygiene, desensitized paths)
$lssFiles = Get-ChildItem -LiteralPath (Join-Path $RepoRoot "config") -Filter "*.lss" -File
$segmentCounts = @{}
foreach ($file in $lssFiles) {
    try {
        [xml]$doc = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8
    } catch {
        Add-Failure "Invalid XML in $($file.Name): $($_.Exception.Message)"
        continue
    }

    $attemptCount = [int]$doc.Run.AttemptCount
    if ($attemptCount -ne 0) {
        Add-Failure "$($file.Name): AttemptCount must be 0 in template (found $attemptCount)"
    }

    $attempts = @($doc.Run.AttemptHistory.Attempt | Where-Object { $_ -ne $null })
    if ($attempts.Count -gt 0) {
        Add-Failure "$($file.Name): AttemptHistory must be empty in template (found $($attempts.Count) entries)"
    }

    $layoutPath = [string]$doc.Run.LayoutPath
    if ($layoutPath -match '(?i)^[A-Z]:\\Users\\') {
        Add-Failure "$($file.Name): LayoutPath contains a local user path: $layoutPath"
    }

    $segments = @($doc.Run.Segments.Segment | Where-Object { $_ -ne $null })
    $segmentCounts[$file.Name] = $segments.Count
    Write-Host "  [OK] $($file.Name): valid XML, $($segments.Count) segments, AttemptCount=0"
}

# 3. Validate .lsl files (XML validity, desensitized ScriptPath)
$lslFiles = Get-ChildItem -LiteralPath (Join-Path $RepoRoot "config") -Filter "*.lsl" -File
foreach ($file in $lslFiles) {
    try {
        [xml]$doc = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8
    } catch {
        Add-Failure "Invalid XML in $($file.Name): $($_.Exception.Message)"
        continue
    }

    $scriptPaths = @($doc.SelectNodes("//ScriptPath") | ForEach-Object { $_.InnerText })
    foreach ($sp in $scriptPaths) {
        if ($sp -match '(?i)^[A-Z]:\\Users\\') {
            Add-Failure "$($file.Name): ScriptPath contains a local user path: $sp"
        }
    }
    Write-Host "  [OK] $($file.Name): valid XML, sanitized ScriptPath"
}

# 4. Validate FarLoneSails.asl thresholds match .lss segment count
$aslPath = Join-Path $RepoRoot "scripts\FarLoneSails.asl"
if (Test-Path -LiteralPath $aslPath) {
    $aslText = Get-Content -LiteralPath $aslPath -Raw -Encoding UTF8

    if ($aslText -match '(?i)[A-Z]:\\Users\\') {
        Add-Failure "scripts/FarLoneSails.asl contains a local user path (C:\Users\...)"
    }

    $m = [regex]::Match($aslText, 'vars\.splitPos\s*=\s*new\s+float\[\]\s*\{([\s\S]*?)\};')
    if (-not $m.Success) {
        Add-Failure "Could not locate vars.splitPos array in scripts/FarLoneSails.asl"
    } else {
        $thresholds = [regex]::Matches($m.Groups[1].Value, '-?\d+(?:\.\d+)?f')
        $expectedSplits = $thresholds.Count + 1
        Write-Host "  [OK] scripts/FarLoneSails.asl: $($thresholds.Count) coordinate thresholds (+1 End = $expectedSplits splits)"

        foreach ($kv in $segmentCounts.GetEnumerator()) {
            if ($kv.Value -ne $expectedSplits) {
                Add-Failure "$($kv.Key) has $($kv.Value) segments, expected $expectedSplits from vars.splitPos ($($thresholds.Count) + 1)"
            }
        }
    }
}

# 5. Validate local file references in README.md
$readmePath = Join-Path $RepoRoot "README.md"
if (Test-Path -LiteralPath $readmePath) {
    $readmeText = Get-Content -LiteralPath $readmePath -Raw -Encoding UTF8
    $imgMatches = [regex]::Matches($readmeText, 'src="([^"]+)"')
    foreach ($match in $imgMatches) {
        $rel = $match.Groups[1].Value
        if ($rel -notmatch '^https?://') {
            $target = Join-Path $RepoRoot ($rel -replace '/', '\')
            if (-not (Test-Path -LiteralPath $target)) {
                Add-Failure "README.md references missing local asset: $rel"
            }
        }
    }
    Write-Host "  [OK] README.md: local asset references verified"
}

if ($failures.Count -gt 0) {
    Write-Host ""
    Write-Host "Verification failed with $($failures.Count) issue(s)." -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "All repository checks passed." -ForegroundColor Green
exit 0

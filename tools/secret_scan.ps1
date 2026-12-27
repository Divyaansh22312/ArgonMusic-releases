<#
.SYNOPSIS
  ArgonMusic Pre-Push Secret Scanner
.DESCRIPTION
  Scans git tracked, staged, and candidate files for forbidden secrets, credentials,
  keystores, private keys, and environment files.
  Returns exit code 0 if clean, 1 if any violation is detected.
#>

[CmdletBinding()]
param()

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Resolve-Path "$ScriptDir\.."
Set-Location $RootDir

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host " Running ArgonMusic Security & Secret Scan" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

$Violations = @()

# 1. Prohibited File Names / Extensions
$ProhibitedFilePatterns = @(
    '*.jks',
    '*.keystore',
    'key.properties',
    'local.properties',
    '.env',
    '.env.*',
    '*.pk8',
    '*.p12',
    '*.pfx',
    '*.apk',
    '*.pem'
)

# Get tracked files
$TrackedFiles = git ls-files
$StagedFiles = git diff --name-only --cached

$AllFilesToCheck = ($TrackedFiles + $StagedFiles) | Select-Object -Unique

foreach ($file in $AllFilesToCheck) {
    if (-not (Test-Path $file)) { continue }
    $fileName = Split-Path $file -Leaf
    foreach ($pattern in $ProhibitedFilePatterns) {
        if ($fileName -like $pattern -or $file -like "*/$pattern") {
            $Violations += "PROHIBITED FILE COMMITTED/STAGED: $file matches pattern '$pattern'"
        }
    }
}

# 2. Secret Content Patterns
$SecretRegexes = @(
    @{ Name = "Private Key Block"; Regex = '-----BEGIN (RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----' },
    @{ Name = "GitHub Personal Access Token"; Regex = 'gh[pousr]_[A-Za-z0-9_]{36,}' },
    @{ Name = "GitHub Fine-Grained Token"; Regex = 'github_pat_[A-Za-z0-9_]{82}' },
    @{ Name = "AWS Access Key"; Regex = 'AKIA[0-9A-Z]{16}' },
    @{ Name = "Google API Key"; Regex = 'AIza[0-9A-Za-z\-_]{35}' },
    @{ Name = "SAPISID / YouTube Cookie"; Regex = 'SAPISID=[A-Za-z0-9_\-\.]{10,}' },
    @{ Name = "Hardcoded Update Private Key"; Regex = 'ARGON_UPDATE_PRIVATE_KEY\s*=\s*["''][0-9a-fA-F]{64,128}["'']' }
)

# Text file extensions to scan for content
$ScanExtensions = @('.dart', '.kt', '.java', '.rs', '.js', '.ts', '.json', '.yaml', '.yml', '.md', '.txt', '.xml', '.gradle', '.kts', '.ps1', '.sh', '.bat', '.cmd')

foreach ($file in $AllFilesToCheck) {
    if (-not (Test-Path $file)) { continue }
    $ext = [System.IO.Path]::GetExtension($file).ToLower()
    if ($ext -notin $ScanExtensions) { continue }

    # Skip secret scan script itself and docs explaining the patterns
    if ($file -like "tools/secret_scan.ps1" -or $file -like "docs/*" -or $file -like "*PATCH_*.md" -or $file -like "CLAUDE.md" -or $file -like "MASTER_PROMPT.md") {
        continue
    }

    try {
        $lines = Get-Content -Path $file -ErrorAction Stop
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $line = $lines[$i]
            foreach ($rule in $SecretRegexes) {
                if ($line -match $rule.Regex) {
                    # Skip known mock tokens in unit/integration tests
                    if ($line -match 'TEST_SESSION_MOCK|dummy_sapisid|secret_cookie_val|1234567890abcdef') {
                        continue
                    }
                    $Violations += "SECRET PATTERN DETECTED: $($rule.Name) in $file at line $($i + 1)"
                }
            }
        }
    } catch {
        # binary or inaccessible
    }
}

if ($Violations.Count -gt 0) {
    Write-Host "`nFAILED: Secret scan found $($Violations.Count) violation(s):" -ForegroundColor Red
    foreach ($v in $Violations) {
        Write-Host "  [!] $v" -ForegroundColor Red
    }
    Write-Host "`nABORTING PUSH: Resolve all secret violations before committing or pushing.`n" -ForegroundColor Red
    exit 1
}

Write-Host "PASSED: Secret scan clean! Zero secrets, keys, or prohibited files detected." -ForegroundColor Green
exit 0

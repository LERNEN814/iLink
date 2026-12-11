<#
.SYNOPSIS
    Build arm64-v8a release APKs for public and optional local-private iLink branches.
.EXAMPLE
    .\tool\build_apks.ps1
    .\tool\build_apks.ps1 -PrivateBranch local/private
#>
param(
    [string]$PublicBranch = "main",
    [string]$PrivateBranch = "",
    [string]$OutDir = "dist"
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $RepoRoot

$pubspec = Get-Content (Join-Path $RepoRoot "pubspec.yaml") -Raw
if ($pubspec -match 'version:\s*([0-9]+\.[0-9]+\.[0-9]+)') {
    $Version = $Matches[1]
} else {
    throw "Could not parse semantic version from pubspec.yaml"
}

$OutPath = if ([System.IO.Path]::IsPathRooted($OutDir)) { $OutDir } else { Join-Path $RepoRoot $OutDir }
New-Item -ItemType Directory -Force -Path $OutPath | Out-Null

$ZipAlign = "C:\AndroidSdk\build-tools\36.0.0\zipalign.exe"
$ApkSigner = "C:\AndroidSdk\build-tools\36.0.0\apksigner.bat"
$TempBase = "E:\Project\temp-builds"

function Assert-BranchExists([string]$Branch) {
    git rev-parse --verify $Branch *> $null
    if ($LASTEXITCODE -ne 0) {
        throw "Git branch '$Branch' does not exist locally."
    }
}

function Verify-Apk([string]$ApkFile) {
    if (Test-Path $ZipAlign) {
        & $ZipAlign -c -P 16 4 $ApkFile
        if ($LASTEXITCODE -ne 0) { throw "zipalign check failed for $ApkFile" }
    }
    if (Test-Path $ApkSigner) {
        & $ApkSigner verify --verbose --print-certs $ApkFile
        if ($LASTEXITCODE -ne 0) { throw "apksigner verification failed for $ApkFile" }
    }
}

function Build-VariantApk([string]$Branch, [string]$OutFileName) {
    Assert-BranchExists $Branch
    $currentBranch = (git rev-parse --abbrev-ref HEAD).Trim()
    $dirtyTracked = git status --porcelain --untracked-files=no
    $useInPlace = ($currentBranch -eq $Branch) -and ([string]::IsNullOrWhiteSpace($dirtyTracked))

    $destApk = Join-Path $OutPath $OutFileName
    $worktreePath = $null

    try {
        if ($useInPlace) {
            Write-Host "`n=== Building $OutFileName in place from '$Branch' ===" -ForegroundColor Cyan
            $buildDir = $RepoRoot
        } else {
            New-Item -ItemType Directory -Force -Path $TempBase | Out-Null
            $safeName = $Branch -replace '[^a-zA-Z0-9_-]', '-'
            $worktreePath = Join-Path $TempBase "ilink-build-$safeName-$PID"
            if (Test-Path $worktreePath) {
                Remove-Item -Recurse -Force $worktreePath
            }
            Write-Host "`n=== Building $OutFileName via clean worktree for '$Branch' ===" -ForegroundColor Cyan
            git worktree add --detach $worktreePath $Branch
            if ($LASTEXITCODE -ne 0) { throw "Failed to create worktree for '$Branch'" }

            $localPropsSrc = Join-Path $RepoRoot "android\local.properties"
            $localPropsDst = Join-Path $worktreePath "android\local.properties"
            if (Test-Path $localPropsSrc) {
                Copy-Item -Force $localPropsSrc $localPropsDst
            }
            $buildDir = $worktreePath
        }

        Push-Location $buildDir
        try {
            flutter pub get --offline
            if ($LASTEXITCODE -ne 0) {
                flutter pub get
                if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed for $Branch" }
            }
            flutter build apk --release --split-per-abi --target-platform android-arm64
            if ($LASTEXITCODE -ne 0) { throw "flutter build apk failed for $Branch" }

            $builtApk = Join-Path $buildDir "build\app\outputs\flutter-apk\app-arm64-v8a-release.apk"
            if (!(Test-Path $builtApk)) { throw "Missing built APK at $builtApk" }
            Copy-Item -Force $builtApk $destApk
        } finally {
            Pop-Location
        }

        Verify-Apk $destApk
        $sizeMb = [math]::Round((Get-Item $destApk).Length / 1MB, 2)
        Write-Host "Built & verified: $destApk ($sizeMb MB)" -ForegroundColor Green
    } finally {
        if ($worktreePath) {
            git worktree remove --force $worktreePath *> $null
            if (Test-Path $worktreePath) {
                Remove-Item -Recurse -Force $worktreePath -ErrorAction SilentlyContinue
            }
        }
    }
}

Build-VariantApk -Branch $PublicBranch -OutFileName "iLink-v$Version-arm64-v8a-public.apk"

if (-not [string]::IsNullOrWhiteSpace($PrivateBranch)) {
    git rev-parse --verify $PrivateBranch *> $null
    if ($LASTEXITCODE -eq 0) {
        Build-VariantApk -Branch $PrivateBranch -OutFileName "iLink-v$Version-arm64-v8a-private.apk"
    } else {
        Write-Warning "PrivateBranch '$PrivateBranch' not found locally; skipped private APK."
    }
}

Write-Host "`nAll requested arm64-v8a APK builds completed in $OutPath." -ForegroundColor Cyan

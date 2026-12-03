[CmdletBinding()]
param(
    [string]$GameRoot = 'F:\Net.Like.Xue.Tokyo.V7',
    [string]$OssDestination = 'oss://like-game/Net.Like.Xue.Tokyo/App/',
    [Alias('PublicBaseUrl')]
    [string]$CdnBaseUrl = 'https://like-game.oss-accelerate.aliyuncs.com/Net.Like.Xue.Tokyo/App',
    [string]$OssUtilPath = $env:OSSUTIL_PATH,
    [string]$IconPng = 'D:\Iris\Documents\GitHub\Net.Like.Xue.Tokyo\Assets\Artists\Arts\Logos\logo.png',
    [string]$HeroArtworkPng = 'D:\Iris\Documents\GitHub\Net.Like.Xue.Tokyo\Assets\Artists\UX\NewLoading\texture_loading_tokyo_rooftop--v2.png',
    [string]$GameName = 'Net.Like.Xue.Tokyo.V7',
    [string]$GameExecutable = 'LikeTokyo.exe',
    [string]$Region = 'cn-shenzhen',
    [bool]$UseCas = $true,
    [string]$CasPrefix = 'objects',
    [switch]$DryRun,
    [switch]$Force,
    [switch]$KeepStaging
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$launcherProject = Join-Path $repositoryRoot 'Net.BITKit.Launcher.WinForm\Net.BITKit.Launcher.WinForm.csproj'
$manifestName = 'manifest.yaml'
$launcherName = 'Net.BITKit.Launcher.exe'
$utf8WithoutBom = [Text.UTF8Encoding]::new($false)
$stagingRoot = $null
$manifestBackup = $null
$launcherBackupPath = $null
$launcherWasReplaced = $false
$committed = $false

function Write-Step([string]$Message) {
    Write-Host "`n==> $Message" -ForegroundColor Cyan
}

function Invoke-Checked([string]$Executable, [string[]]$ArgumentList) {
    & $Executable @ArgumentList
    if ($LASTEXITCODE -ne 0) {
        throw "命令失败，退出码 $LASTEXITCODE：$Executable $($ArgumentList -join ' ')"
    }
}

function Resolve-OssUtil([string]$ConfiguredPath) {
    $candidates = [Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($ConfiguredPath)) {
        $candidates.Add($ConfiguredPath)
    }

    $candidates.Add('D:\Iris\Applications\ossutil-2\ossutil.exe')
    $command = Get-Command 'ossutil.exe' -ErrorAction SilentlyContinue
    if ($null -ne $command) {
        $candidates.Add($command.Source)
    }

    foreach ($candidate in $candidates) {
        $path = if (Test-Path -LiteralPath $candidate -PathType Container) {
            Join-Path $candidate 'ossutil.exe'
        }
        else {
            $candidate
        }

        if (Test-Path -LiteralPath $path -PathType Leaf) {
            return [IO.Path]::GetFullPath($path)
        }
    }

    throw '找不到 ossutil.exe。请设置 OSSUTIL_PATH，或使用 -OssUtilPath 指定路径。'
}

function Convert-PngToMultiSizeIco([string]$SourcePath, [string]$DestinationPath) {
    Add-Type -AssemblyName System.Drawing
    $sizes = @(16, 32, 48, 64, 128, 256)
    $source = [Drawing.Bitmap]::new($SourcePath)
    $images = [Collections.Generic.List[byte[]]]::new()
    try {
        foreach ($size in $sizes) {
            $bitmap = [Drawing.Bitmap]::new($size, $size, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
            $graphics = [Drawing.Graphics]::FromImage($bitmap)
            try {
                $graphics.Clear([Drawing.Color]::Transparent)
                $graphics.CompositingMode = [Drawing.Drawing2D.CompositingMode]::SourceCopy
                $graphics.CompositingQuality = [Drawing.Drawing2D.CompositingQuality]::HighQuality
                $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
                $graphics.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::HighQuality
                $graphics.DrawImage($source, 0, 0, $size, $size)
            }
            finally {
                $graphics.Dispose()
            }

            $memory = [IO.MemoryStream]::new()
            try {
                $bitmap.Save($memory, [Drawing.Imaging.ImageFormat]::Png)
                $images.Add($memory.ToArray())
            }
            finally {
                $memory.Dispose()
                $bitmap.Dispose()
            }
        }
    }
    finally {
        $source.Dispose()
    }

    $stream = [IO.File]::Open($DestinationPath, [IO.FileMode]::Create, [IO.FileAccess]::Write)
    $writer = [IO.BinaryWriter]::new($stream)
    try {
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]$sizes.Count)
        $offset = 6 + (16 * $sizes.Count)
        for ($index = 0; $index -lt $sizes.Count; $index++) {
            $dimension = if ($sizes[$index] -eq 256) { 0 } else { $sizes[$index] }
            $writer.Write([byte]$dimension)
            $writer.Write([byte]$dimension)
            $writer.Write([byte]0)
            $writer.Write([byte]0)
            $writer.Write([uint16]1)
            $writer.Write([uint16]32)
            $writer.Write([uint32]$images[$index].Length)
            $writer.Write([uint32]$offset)
            $offset += $images[$index].Length
        }

        foreach ($image in $images) {
            $writer.Write($image)
        }
    }
    finally {
        $writer.Dispose()
        $stream.Dispose()
    }
}

function Restore-File([string]$Path, [byte[]]$Backup) {
    if ($null -eq $Backup) {
        Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    }
    else {
        [IO.File]::WriteAllBytes($Path, $Backup)
    }
}

if (-not ([System.Management.Automation.PSTypeName]'BitkitOssHashHelper').Type) {
    Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Security.Cryptography;

public static class BitkitOssHashHelper {
    private static readonly ulong[] Table = new ulong[256];
    static BitkitOssHashHelper() {
        const ulong poly = 0xC96C5795D7870F42UL;
        for (ulong i = 0; i < 256; i++) {
            ulong crc = i;
            for (int j = 0; j < 8; j++) {
                if ((crc & 1UL) != 0) crc = (crc >> 1) ^ poly;
                else crc >>= 1;
            }
            Table[i] = crc;
        }
    }
    public static ulong ComputeCrc64(string path) {
        ulong crc = 0xFFFFFFFFFFFFFFFFUL;
        byte[] buf = new byte[1024 * 1024];
        using (var fs = File.OpenRead(path)) {
            int n;
            while ((n = fs.Read(buf, 0, buf.Length)) > 0) {
                for (int i = 0; i < n; i++) {
                    crc = Table[(crc ^ buf[i]) & 0xFF] ^ (crc >> 8);
                }
            }
        }
        return crc ^ 0xFFFFFFFFFFFFFFFFUL;
    }
    public static string ComputeMd5Hex(string path) {
        using (var md5 = MD5.Create())
        using (var fs = File.OpenRead(path)) {
            return BitConverter.ToString(md5.ComputeHash(fs)).Replace("-", "").ToUpperInvariant();
        }
    }
}
"@
}

function Get-OssObjectIndex([string]$OssUtilExe, [string]$OssPrefix, [string]$OssRegion) {
    $prefixNorm = $OssPrefix.TrimEnd('/') + '/'
    $lines = & $OssUtilExe ls $prefixNorm -r --region $OssRegion
    if ($LASTEXITCODE -ne 0) {
        throw "ossutil ls 失败：$prefixNorm"
    }
    $map = @{}
    $rx = [regex]'^\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2}\s+[+-]\d{4}\s+\S+\s+(\d+)\s+\S+\s+([0-9A-Fa-f-]+)\s+(oss://.+)$'
    foreach ($line in $lines) {
        $m = $rx.Match($line)
        if ($m.Success) {
            $size = [int64]$m.Groups[1].Value
            $etag = $m.Groups[2].Value.Trim('"').ToUpperInvariant()
            $uri = $m.Groups[3].Value.Trim()
            if ($uri.StartsWith($prefixNorm, [StringComparison]::OrdinalIgnoreCase)) {
                $rel = $uri.Substring($prefixNorm.Length)
                if ($rel -and -not $rel.EndsWith('/')) {
                    $map[$rel] = [PSCustomObject]@{ Size = $size; ETag = $etag; Uri = $uri }
                }
            }
        }
    }
    return $map
}

function Get-OssObjectCrc64([string]$OssUtilExe, [string]$ObjectUri, [string]$OssRegion) {
    $statLines = & $OssUtilExe stat $ObjectUri --region $OssRegion
    if ($LASTEXITCODE -ne 0) {
        throw "ossutil stat 失败：$ObjectUri"
    }
    foreach ($sl in $statLines) {
        if ($sl -match '^\s*X-Oss-Hash-Crc64ecma\s*:\s*(\d+)\s*$') {
            return [uint64]$Matches[1]
        }
    }
    return $null
}

function Find-OssContentMismatches(
    [string]$OssUtilExe,
    [string]$OssPrefix,
    [string]$OssRegion,
    [object[]]$ObjectsToVerify
) {
    $remote = Get-OssObjectIndex -OssUtilExe $OssUtilExe -OssPrefix $OssPrefix -OssRegion $OssRegion
    $mismatches = [Collections.Generic.List[object]]::new()
    foreach ($item in $ObjectsToVerify) {
        $key = $item.RemoteKey
        $localPath = $item.LocalPath
        $localSize = $item.Size
        if (-not $remote.ContainsKey($key)) {
            $mismatches.Add([PSCustomObject]@{ RemoteKey = $key; LocalPath = $localPath; Size = $localSize; Reason = 'MISSING' })
            continue
        }
        $ro = $remote[$key]
        if ($ro.Size -ne $localSize) {
            $mismatches.Add([PSCustomObject]@{ RemoteKey = $key; LocalPath = $localPath; Size = $localSize; Reason = 'SIZE_DIFF' })
            continue
        }
        if ($ro.ETag.Contains('-')) {
            $localCrc = [BitkitOssHashHelper]::ComputeCrc64($localPath)
            $ossCrc = Get-OssObjectCrc64 -OssUtilExe $OssUtilExe -ObjectUri $ro.Uri -OssRegion $OssRegion
            if ($null -eq $ossCrc -or $localCrc -ne $ossCrc) {
                $mismatches.Add([PSCustomObject]@{ RemoteKey = $key; LocalPath = $localPath; Size = $localSize; Reason = 'CRC64_DIFF' })
            }
        }
        else {
            $localMd5 = [BitkitOssHashHelper]::ComputeMd5Hex($localPath)
            if ($localMd5 -ne $ro.ETag) {
                $mismatches.Add([PSCustomObject]@{ RemoteKey = $key; LocalPath = $localPath; Size = $localSize; Reason = 'MD5_DIFF' })
            }
        }
    }
    return ,$mismatches
}

$resolvedGameRoot = [IO.Path]::GetFullPath($GameRoot)
if (-not (Test-Path -LiteralPath $resolvedGameRoot -PathType Container)) {
    throw "游戏目录不存在：$resolvedGameRoot"
}

if (-not (Test-Path -LiteralPath $launcherProject -PathType Leaf)) {
    throw "启动器项目不存在：$launcherProject"
}

if (-not (Test-Path -LiteralPath $IconPng -PathType Leaf)) {
    throw "图标 PNG 不存在：$IconPng"
}

$resolvedOssUtil = Resolve-OssUtil $OssUtilPath
$gameManifestPath = Join-Path $resolvedGameRoot $manifestName
$gameLauncherPath = Join-Path $resolvedGameRoot $launcherName
$gameExecutablePath = Join-Path $resolvedGameRoot $GameExecutable
if (-not (Test-Path -LiteralPath $gameExecutablePath -PathType Leaf)) {
    throw "游戏主程序不存在：$gameExecutablePath"
}

Write-Host 'Like Tokyo OSS 专用发布' -ForegroundColor Yellow
Write-Host "游戏目录：$resolvedGameRoot"
Write-Host "OSS 目标：$OssDestination"
Write-Host "CDN 下载：$($CdnBaseUrl.TrimEnd('/'))"
Write-Host "ossutil：$resolvedOssUtil"
Write-Host "模式：$(if ($DryRun) { '模拟，不写 OSS' } else { '正式发布' })"

if (-not $DryRun -and -not $Force) {
    $confirmation = Read-Host '输入 PUBLISH 继续正式发布'
    if ($confirmation -cne 'PUBLISH') {
        throw '发布已取消。'
    }
}

$manifestBackup = if (Test-Path -LiteralPath $gameManifestPath -PathType Leaf) {
    [IO.File]::ReadAllBytes($gameManifestPath)
}
else {
    $null
}

$parent = Split-Path -Parent $resolvedGameRoot
$stagingRoot = Join-Path $parent ('.bitkit-publish-' + [Guid]::NewGuid().ToString('N'))
$launcherOutput = Join-Path $stagingRoot 'launcher'
$fileListPath = Join-Path $stagingRoot 'files.txt'
$iconPath = Join-Path $stagingRoot 'launcher.ico'
$remoteManifestCheck = Join-Path $stagingRoot 'manifest.remote.yaml'
New-Item -ItemType Directory -Path $launcherOutput | Out-Null

try {
    Write-Step '生成多尺寸 Windows 图标并发布单文件启动器'
    Convert-PngToMultiSizeIco $IconPng $iconPath
    Invoke-Checked 'dotnet' @(
        'publish', $launcherProject,
        '-c', 'Release',
        '-r', 'win-x64',
        '--self-contained', 'true',
        '-o', $launcherOutput,
        "-p:ApplicationIcon=$iconPath",
        '-p:LauncherTheme=tokyo',
        "-p:LauncherArtwork=$HeroArtworkPng",
        "-p:LauncherLogo=$IconPng",
        '-p:LauncherProductId=net.like-xue.like-tokyo',
        '-p:LauncherDisplayName=Like Tokyo',
        "-p:LauncherManifestUrl=$($CdnBaseUrl.TrimEnd('/'))/manifest.yaml",
        '-p:LauncherInstallDirectory=Net.Like.Xue.Tokyo',
        '-p:LauncherGameDataDirectory=%USERPROFILE%\AppData\LocalLow\LikeXue\LikeTokyo'
    )

    $publishedLauncher = Join-Path $launcherOutput $launcherName
    if (-not (Test-Path -LiteralPath $publishedLauncher -PathType Leaf)) {
        throw "未找到发布后的启动器：$publishedLauncher"
    }

    if (Test-Path -LiteralPath $gameLauncherPath -PathType Leaf) {
        $launcherBackupPath = Join-Path $stagingRoot 'launcher.previous.exe'
        Copy-Item -LiteralPath $gameLauncherPath -Destination $launcherBackupPath
    }

    Copy-Item -LiteralPath $publishedLauncher -Destination $gameLauncherPath -Force
    $launcherWasReplaced = $true

    Write-Step '生成 SHA-256 清单和精确发布文件列表'
    $casMapPath = Join-Path $stagingRoot 'cas-map.tsv'
    $generateArgs = @(
        'generate', $resolvedGameRoot,
        '--file-list', $fileListPath,
        '--name', $GameName,
        '--base-url', $CdnBaseUrl.TrimEnd('/'),
        '--launcher', $GameExecutable
    )
    if ($UseCas) {
        $generateArgs += @('--cas', '--cas-prefix', $CasPrefix, '--cas-map', $casMapPath)
    }

    Invoke-Checked $publishedLauncher $generateArgs

    $manifestText = [IO.File]::ReadAllText($gameManifestPath)
    if ($manifestText -notmatch '(?m)^hashAlgorithm:\s*SHA256\s*$') {
        throw '生成后的清单没有使用 SHA256。'
    }

    if ($manifestText -match '(?mi)^\s*- path:\s*(manifest\.yaml|\.gitignore)\s*$') {
        throw '生成后的清单错误地包含 manifest.yaml 或 .gitignore。'
    }

    $manifestVersion = if ($manifestText -match '(?m)^version:\s*(\S+)\s*$') { $Matches[1].Trim() } else { [DateTime]::UtcNow.ToString('yyyy.MM.dd.HHmmss') }

    $relativeFiles = [IO.File]::ReadAllLines($fileListPath) |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    if ($relativeFiles.Count -eq 0) {
        throw '发布文件列表为空。'
    }

    Write-Step "按清单校验发布文件列表（$($relativeFiles.Count) 个文件，模式：$(if ($UseCas) { "CAS ($CasPrefix/)" } else { '直链' })）"
    $rootPrefix = $resolvedGameRoot.TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    [int64]$totalBytes = 0
    $objectsToVerify = [Collections.Generic.List[object]]::new()
    $seenKeys = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)

    if ($UseCas) {
        foreach ($line in [IO.File]::ReadAllLines($casMapPath)) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $parts = $line -split "`t"
            $relativeFile = $parts[0]
            $casUrl = $parts[1]
            $normalized = $relativeFile.Replace('/', [IO.Path]::DirectorySeparatorChar)
            $sourcePath = [IO.Path]::GetFullPath((Join-Path $resolvedGameRoot $normalized))
            if (-not $sourcePath.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
                throw "清单路径越出游戏目录：$relativeFile"
            }
            if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
                throw "清单文件不存在：$relativeFile"
            }
            $fileLen = (Get-Item -LiteralPath $sourcePath).Length
            $totalBytes += $fileLen
            if ($seenKeys.Add($casUrl)) {
                $objectsToVerify.Add([PSCustomObject]@{
                    RemoteKey = $casUrl
                    LocalPath = $sourcePath
                    Size      = $fileLen
                })
            }
        }
    }
    else {
        foreach ($relativeFile in $relativeFiles) {
            $normalized = $relativeFile.Replace('/', [IO.Path]::DirectorySeparatorChar)
            $sourcePath = [IO.Path]::GetFullPath((Join-Path $resolvedGameRoot $normalized))
            if (-not $sourcePath.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
                throw "清单路径越出游戏目录：$relativeFile"
            }
            if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
                throw "清单文件不存在：$relativeFile"
            }
            $fileLen = (Get-Item -LiteralPath $sourcePath).Length
            $totalBytes += $fileLen
            $objectsToVerify.Add([PSCustomObject]@{
                RemoteKey = $relativeFile
                LocalPath = $sourcePath
                Size      = $fileLen
            })
        }
    }

    Write-Host ("发布内容：{0} 个文件（去重对象 {1} 个），{2:N2} GiB" -f `
            $relativeFiles.Count, $objectsToVerify.Count, ($totalBytes / 1GB))

    Write-Step '按内容哈希（MD5 + CRC64）比对 OSS 并仅强传缺失/失配对象'
    $mismatches = Find-OssContentMismatches `
        -OssUtilExe $resolvedOssUtil `
        -OssPrefix $OssDestination `
        -OssRegion $Region `
        -ObjectsToVerify $objectsToVerify.ToArray()

    Write-Host ("待上传对象：{0} / {1}" -f $mismatches.Count, $objectsToVerify.Count)
    if ($mismatches.Count -gt 0) {
        if ($DryRun) {
            $mismatches | Select-Object -First 30 | ForEach-Object {
                Write-Host ("  [DRY-RUN] {0} ({1}, {2} B)" -f $_.RemoteKey, $_.Reason, $_.Size)
            }
        }
        else {
            $uploadStage = Join-Path $stagingRoot 'oss-upload'
            New-Item -ItemType Directory -Path $uploadStage -Force | Out-Null
            foreach ($m in $mismatches) {
                $stageTarget = Join-Path $uploadStage ($m.RemoteKey -replace '/', '\')
                $stageDir = Split-Path -Parent $stageTarget
                if (-not (Test-Path -LiteralPath $stageDir)) {
                    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
                }
                try {
                    New-Item -ItemType HardLink -Path $stageTarget -Target $m.LocalPath | Out-Null
                }
                catch {
                    Copy-Item -LiteralPath $m.LocalPath -Destination $stageTarget -Force
                }
            }

            $cpArgs = @(
                'cp', '-r',
                ($uploadStage.TrimEnd('\') + '\'),
                ($OssDestination.TrimEnd('/') + '/'),
                '-f',
                '--region', $Region
            )
            if ($UseCas) {
                $cpArgs += @('--cache-control', 'public, max-age=31536000, immutable')
            }
            Invoke-Checked $resolvedOssUtil $cpArgs

            Write-Step '发布前硬门禁：二次全量内容哈希核验（必须 0 失配才放行 manifest.yaml）'
            $postMismatches = Find-OssContentMismatches `
                -OssUtilExe $resolvedOssUtil `
                -OssPrefix $OssDestination `
                -OssRegion $Region `
                -ObjectsToVerify $objectsToVerify.ToArray()
            if ($postMismatches.Count -ne 0) {
                $postMismatches | Select-Object -First 20 | ForEach-Object {
                    Write-Host ("  [STILL BAD] {0} ({1})" -f $_.RemoteKey, $_.Reason) -ForegroundColor Red
                }
                throw "发布前门禁拦截：仍有 $($postMismatches.Count) 个 OSS 对象内容不一致，已中止发布 manifest.yaml。"
            }
            Write-Host ("门禁通过：{0}/{0} 个对象与 OSS 字节级完全一致。" -f $objectsToVerify.Count) -ForegroundColor Green
        }
    }

    if ($UseCas) {
        Write-Step "归档不可变清单快照 manifests/$manifestVersion.yaml"
        $snapshotArgs = @(
            'cp',
            $gameManifestPath,
            ($OssDestination.TrimEnd('/') + '/manifests/' + $manifestVersion + '.yaml'),
            '-f',
            '--region', $Region,
            '--content-type', 'application/yaml',
            '--cache-control', 'public, max-age=31536000, immutable'
        )
        if ($DryRun) { $snapshotArgs += '--dry-run' }
        Invoke-Checked $resolvedOssUtil $snapshotArgs
    }

    Write-Step '最后原子发布 manifest.yaml'
    $manifestArguments = @(
        'cp',
        $gameManifestPath,
        ($OssDestination.TrimEnd('/') + '/' + $manifestName),
        '-f',
        '--region', $Region,
        '--content-type', 'application/yaml',
        '--cache-control', 'no-cache, no-store, must-revalidate'
    )
    if ($DryRun) {
        $manifestArguments += '--dry-run'
    }

    Invoke-Checked $resolvedOssUtil $manifestArguments

    if ($DryRun) {
        Write-Host "`nDRY RUN 通过：OSS 未发生更改。" -ForegroundColor Green
    }
    else {
        $committed = $true
        Write-Step '从公网重新下载 manifest.yaml 并核对内容'
        $verificationUrl = $CdnBaseUrl.TrimEnd('/') + '/' + $manifestName + '?publish=' + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $webClient = [Net.WebClient]::new()
        try {
            $webClient.DownloadFile($verificationUrl, $remoteManifestCheck)
        }
        finally {
            $webClient.Dispose()
        }

        $localHash = (Get-FileHash -LiteralPath $gameManifestPath -Algorithm SHA256).Hash
        $remoteHash = (Get-FileHash -LiteralPath $remoteManifestCheck -Algorithm SHA256).Hash
        if ($localHash -ne $remoteHash) {
            throw 'OSS 已提交新清单，但 CDN 回读内容不一致。请检查 CDN 缓存规则或执行缓存刷新。'
        }

        Write-Host "`n发布完成：$($CdnBaseUrl.TrimEnd('/'))/$manifestName" -ForegroundColor Green
    }
}
finally {
    if ($DryRun -or -not $committed) {
        Restore-File $gameManifestPath $manifestBackup
        if ($launcherWasReplaced) {
            if ($null -ne $launcherBackupPath -and (Test-Path -LiteralPath $launcherBackupPath -PathType Leaf)) {
                Copy-Item -LiteralPath $launcherBackupPath -Destination $gameLauncherPath -Force
            }
            else {
                Remove-Item -LiteralPath $gameLauncherPath -Force -ErrorAction SilentlyContinue
            }
        }
    }

    if (-not $KeepStaging -and $null -ne $stagingRoot) {
        $resolvedParent = [IO.Path]::GetFullPath((Split-Path -Parent $resolvedGameRoot))
        $resolvedStaging = [IO.Path]::GetFullPath($stagingRoot)
        $parentPrefix = $resolvedParent.TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
        if ($resolvedStaging.StartsWith($parentPrefix, [StringComparison]::OrdinalIgnoreCase) -and
            (Split-Path -Leaf $resolvedStaging).StartsWith('.bitkit-publish-', [StringComparison]::Ordinal)) {
            Remove-Item -LiteralPath $resolvedStaging -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

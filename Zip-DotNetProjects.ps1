param(
    [Parameter(Mandatory=$false)]
    [string]$ProjectsFolder,
    
    [Parameter(Mandatory=$false)]
    [string]$OutputFolder,
    
    [Parameter(Mandatory=$false)]
    [int]$MaxParallelJobs = 0,
    
    [Parameter(Mandatory=$false)]
    [ValidateSet('Fastest', 'Optimal', 'NoCompression')]
    [string]$CompressionLevel = 'Fastest'
)

# Load System.IO.Compression for faster zipping
Add-Type -AssemblyName System.IO.Compression.FileSystem

# Determine optimal parallel jobs (use CPU count if not specified)
if ($MaxParallelJobs -le 0) {
    $MaxParallelJobs = [Math]::Min([Environment]::ProcessorCount, 8)
}

# If no folder is provided, prompt the user
if ([string]::IsNullOrWhiteSpace($ProjectsFolder)) {
    $ProjectsFolder = Read-Host "Enter the path to the projects folder"
}

# Validate the projects folder exists
if (-not (Test-Path $ProjectsFolder)) {
    Write-Host "ERROR: The folder '$ProjectsFolder' does not exist!" -ForegroundColor Red
    exit
}

# If no output folder is provided, create one in the same parent directory
if ([string]::IsNullOrWhiteSpace($OutputFolder)) {
    $parentFolder = Split-Path $ProjectsFolder -Parent
    $projectsFolderName = Split-Path $ProjectsFolder -Leaf
    $OutputFolder = Join-Path $parentFolder "${projectsFolderName}_zipped"
}

# If output folder exists, append number suffix until we find an available name
$baseOutputFolder = $OutputFolder
$counter = 1
$suffixAdded = $false
while (Test-Path $OutputFolder) {
    $OutputFolder = "${baseOutputFolder}_${counter}"
    $counter++
    $suffixAdded = $true
}

# Expanded folders to exclude (case-insensitive) - comprehensive list for .NET projects
$excludeFolders = @(
    # Build outputs
    'bin', 'obj', 'Debug', 'Release', 'x64', 'x86', 'AnyCPU', 'ARM', 'ARM64',
    # IDE folders
    '.vs', '.vscode', '.idea', '.vsidx',
    # Package managers
    'packages', 'node_modules', '.nuget', 'NuGetPackages',
    # Version control
    '.git', '.svn', '.hg', '.bzr',
    # Test results
    'TestResults', 'coverage', 'coveragereport', '.axoCover', '.coverage',
    # Logs and caches
    'logs', '_ReSharper.Caches', 'artifacts', '.cache', '.temp',
    # Other build artifacts
    'PublishProfiles', 'publish', 'publishoutput', 'publishoutputs',
    'AppPackages', 'BundleArtifacts', 'AppxPackages',
    # Other
    '.localhistory', '.history',
    'Backup', 'backup', 'Backups', 'backups',
    'Temporary', 'temporary', 'Temp', 'temp'
)

# Expanded file patterns to exclude
$excludeFilePatterns = @(
    '*.log', '*.user', '*.suo', '*.userosscache', '*.sln.docstates',
    '*.cache', '*.tmp', '*.temp', '*.bak', '*.backup',
    '*.swp', '*.swo', '*~', '*.orig',
    'Thumbs.db', '.DS_Store', 'desktop.ini',
    '*.pdb', '*.cache', '*.ilk', '*.exp', '*.lib', '*.obj',
    '*.exe', '*.dll', '*.winmd', '*.appx', '*.appxbundle',
    '*.msix', '*.msixbundle', '*.appxupload', '*.msixupload'
)

# Create output folder
New-Item -ItemType Directory -Path $OutputFolder -Force | Out-Null
if ($suffixAdded) {
    Write-Host "Output folder already existed. Created: $OutputFolder" -ForegroundColor Yellow
} else {
    Write-Host "Created output folder: $OutputFolder" -ForegroundColor Green
}

# Get all subdirectories (each representing a project)
$projectFolders = Get-ChildItem -Path $ProjectsFolder -Directory

if ($projectFolders.Count -eq 0) {
    Write-Host "No project folders found in $ProjectsFolder" -ForegroundColor Yellow
    exit
}

# Initialize summary data
$script:processSummary = @{
    StartTime = Get-Date
    Projects = @()
    TotalProjects = $projectFolders.Count
    SuccessfulProjects = 0
    FailedProjects = 0
    TotalFilesZipped = 0
    TotalFoldersZipped = 0
    TotalSizeMB = 0
}

Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "Projects Folder: $ProjectsFolder" -ForegroundColor Cyan
Write-Host "Output Folder: $OutputFolder" -ForegroundColor Cyan
Write-Host "Found $($projectFolders.Count) project(s) to zip..." -ForegroundColor Cyan
Write-Host "Parallel Jobs: $MaxParallelJobs" -ForegroundColor Cyan
Write-Host "Compression Level: $CompressionLevel" -ForegroundColor Cyan
Write-Host "Excluding folders: $($excludeFolders.Count) patterns" -ForegroundColor Yellow
Write-Host "Excluding files: $($excludeFilePatterns.Count) patterns" -ForegroundColor Yellow
Write-Host "========================================`n" -ForegroundColor Cyan

function Get-CompressionLevel {
    param([string]$Level)
    switch ($Level) {
        'Fastest' { return [System.IO.Compression.CompressionLevel]::Fastest }
        'Optimal' { return [System.IO.Compression.CompressionLevel]::Optimal }
        'NoCompression' { return [System.IO.Compression.CompressionLevel]::NoCompression }
        default { return [System.IO.Compression.CompressionLevel]::Fastest }
    }
}

function Test-ShouldExclude {
    param(
        [System.IO.FileSystemInfo]$Item,
        [string[]]$ExcludeFolders,
        [string[]]$ExcludeFilePatterns,
        [string]$ProjectPath
    )
    
    $name = $Item.Name
    $isDirectory = $Item -is [System.IO.DirectoryInfo]
    
    if ($isDirectory) {
        # Check if folder name matches exclusion pattern
        foreach ($excludeFolder in $ExcludeFolders) {
            if ($name -eq $excludeFolder -or $name -like $excludeFolder) {
                return $true
            }
        }
    } else {
        # Check if file name matches exclusion pattern
        foreach ($pattern in $ExcludeFilePatterns) {
            if ($name -like $pattern) {
                return $true
            }
        }
    }
    
    return $false
}

function Get-FilesToZip {
    param(
        [string]$ProjectPath,
        [string[]]$ExcludeFolders,
        [string[]]$ExcludeFilePatterns
    )
    
    $filesToZip = New-Object System.Collections.Generic.List[System.IO.FileInfo]
    $foldersToZip = New-Object System.Collections.Generic.List[System.IO.DirectoryInfo]
    $excludedFolders = New-Object System.Collections.Generic.HashSet[string]
    $excludedFiles = 0
    
    function Process-Directory {
        param([System.IO.DirectoryInfo]$Directory)
        
        try {
            $items = $Directory.GetFileSystemInfos()
            foreach ($item in $items) {
                # Check if item is a directory or file
                $isDirectory = $item -is [System.IO.DirectoryInfo]
                
                if (Test-ShouldExclude -Item $item -ExcludeFolders $ExcludeFolders -ExcludeFilePatterns $ExcludeFilePatterns -ProjectPath $ProjectPath) {
                    if ($isDirectory) {
                        [void]$excludedFolders.Add($item.FullName)
                        $excludedFiles++
                    } else {
                        $excludedFiles++
                    }
                    continue
                }
                
                if ($isDirectory) {
                    $subDir = [System.IO.DirectoryInfo]$item
                    $filesBefore = $filesToZip.Count
                    $foldersBefore = $foldersToZip.Count
                    Process-Directory -Directory $subDir
                    
                    # Check if directory is empty (no files or folders were added during recursive processing)
                    if ($filesToZip.Count -eq $filesBefore -and $foldersToZip.Count -eq $foldersBefore) {
                        $foldersToZip.Add($subDir)
                    }
                } else {
                    $fileInfo = [System.IO.FileInfo]$item
                    if ($fileInfo.Exists) {
                        $filesToZip.Add($fileInfo)
                    }
                }
            }
        }
        catch {
            Write-Warning "Error processing directory $($Directory.FullName): $($_.Exception.Message)"
        }
    }
    
    $rootDir = [System.IO.DirectoryInfo]$ProjectPath
    Process-Directory -Directory $rootDir
    
    return @{
        Files = $filesToZip
        Folders = $foldersToZip
        FoldersDeleted = $excludedFolders.Count
        FilesDeleted = $excludedFiles
    }
}

function New-ZipFromDirectory {
    param(
        [string]$SourcePath,
        [string]$ZipPath,
        [System.IO.Compression.CompressionLevel]$CompressionLevel,
        [string[]]$ExcludeFolders,
        [string[]]$ExcludeFilePatterns
    )
    
    $filesToZip = Get-FilesToZip -ProjectPath $SourcePath -ExcludeFolders $ExcludeFolders -ExcludeFilePatterns $ExcludeFilePatterns
    
    if ($filesToZip.Files.Count -eq 0 -and $filesToZip.Folders.Count -eq 0) {
        Write-Warning "No files found to zip in $SourcePath"
        return $filesToZip
    }
    
    $zip = [System.IO.Compression.ZipFile]::Open($ZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
    
    try {
        foreach ($file in $filesToZip.Files) {
            if ($file.Exists) {
                try {
                    $relativePath = $file.FullName.Substring($SourcePath.Length).TrimStart('\', '/')
                    [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $relativePath, $CompressionLevel) | Out-Null
                }
                catch {
                    Write-Warning "Failed to add file $($file.FullName): $($_.Exception.Message)"
                }
            }
        }
        
        foreach ($folder in $filesToZip.Folders) {
            $relativePath = $folder.FullName.Substring($SourcePath.Length).TrimStart('\', '/')
            if (-not [string]::IsNullOrWhiteSpace($relativePath)) {
                try {
                    $zip.CreateEntry("$relativePath/") | Out-Null
                }
                catch {
                    Write-Warning "Failed to add folder $($folder.FullName): $($_.Exception.Message)"
                }
            }
        }
    }
    finally {
        $zip.Dispose()
    }
    
    return $filesToZip
}

$compressionLevelEnum = Get-CompressionLevel -Level $CompressionLevel

function Compress-Project {
    param(
        [System.IO.DirectoryInfo]$Project,
        [string]$OutputFolder,
        [string[]]$ExcludeFolders,
        [string[]]$ExcludeFilePatterns,
        [System.IO.Compression.CompressionLevel]$CompressionLevel
    )
    
    $projectName = $Project.Name
    $projectPath = $Project.FullName
    $zipFilePath = Join-Path $OutputFolder "$projectName.zip"
    
    $projectStartTime = Get-Date
    $projectData = @{
        Name = $projectName
        StartTime = $projectStartTime
        EndTime = $null
        Duration = $null
        Success = $false
        ErrorMessage = $null
        FilesZipped = 0
        FoldersZipped = 0
        ZipSizeMB = 0
        FoldersDeleted = 0
        FilesDeleted = 0
    }
    
    Write-Host "[$projectName] Starting..." -ForegroundColor Cyan
    
    try {
        if (Test-Path $zipFilePath) {
            Remove-Item $zipFilePath -Force
        }
        
        Write-Host "[$projectName] Scanning and filtering files..." -ForegroundColor Gray
        $result = New-ZipFromDirectory -SourcePath $projectPath -ZipPath $zipFilePath -CompressionLevel $CompressionLevel -ExcludeFolders $ExcludeFolders -ExcludeFilePatterns $ExcludeFilePatterns
        
        $projectData.FilesZipped = $result.Files.Count
        $projectData.FoldersZipped = $result.Folders.Count
        $projectData.FoldersDeleted = $result.FoldersDeleted
        $projectData.FilesDeleted = $result.FilesDeleted
        
        $zipSize = (Get-Item $zipFilePath).Length / 1MB
        $projectData.ZipSizeMB = [math]::Round($zipSize, 2)
        
        $projectEndTime = Get-Date
        $projectData.EndTime = $projectEndTime
        $projectData.Duration = ($projectEndTime - $projectStartTime).TotalSeconds
        $projectData.Success = $true
        
        Write-Host "[$projectName] ✓ Completed: $($projectData.ZipSizeMB) MB, $($projectData.FilesZipped) files in $([math]::Round($projectData.Duration, 2))s" -ForegroundColor Green
    }
    catch {
        $projectEndTime = Get-Date
        $projectData.EndTime = $projectEndTime
        $projectData.Duration = ($projectEndTime - $projectStartTime).TotalSeconds
        $projectData.Success = $false
        $projectData.ErrorMessage = $_.Exception.Message
        $projectData.ErrorDetails = $_.Exception.ToString()
        
        Write-Host "[$projectName] ✗ ERROR: $($_.Exception.Message)" -ForegroundColor Red
    }
    
    return $projectData
}

if ($PSVersionTable.PSVersion.Major -ge 7) {
    Write-Host "Using parallel processing (PowerShell 7+)..." -ForegroundColor Green
    $projectFolders | ForEach-Object -Parallel {
        $project = $_
        $OutputFolder = $using:OutputFolder
        $excludeFolders = $using:excludeFolders
        $excludeFilePatterns = $using:excludeFilePatterns
        $compressionLevelEnum = $using:compressionLevelEnum
        
        function Get-CompressionLevel {
            param([string]$Level)
            switch ($Level) {
                'Fastest' { return [System.IO.Compression.CompressionLevel]::Fastest }
                'Optimal' { return [System.IO.Compression.CompressionLevel]::Optimal }
                'NoCompression' { return [System.IO.Compression.CompressionLevel]::NoCompression }
                default { return [System.IO.Compression.CompressionLevel]::Fastest }
            }
        }
        
        function Test-ShouldExclude {
            param(
                [System.IO.FileSystemInfo]$Item,
                [string[]]$ExcludeFolders,
                [string[]]$ExcludeFilePatterns,
                [string]$ProjectPath
            )
            
            $name = $Item.Name
            $isDirectory = $Item -is [System.IO.DirectoryInfo]
            
            if ($isDirectory) {
                # Check if folder name matches exclusion pattern
                foreach ($excludeFolder in $ExcludeFolders) {
                    if ($name -eq $excludeFolder -or $name -like $excludeFolder) {
                        return $true
                    }
                }
            } else {
                # Check if file name matches exclusion pattern
                foreach ($pattern in $ExcludeFilePatterns) {
                    if ($name -like $pattern) {
                        return $true
                    }
                }
            }
            return $false
        }
        
        function Get-FilesToZip {
            param(
                [string]$ProjectPath,
                [string[]]$ExcludeFolders,
                [string[]]$ExcludeFilePatterns
            )
            
            $filesToZip = New-Object System.Collections.Generic.List[System.IO.FileInfo]
            $foldersToZip = New-Object System.Collections.Generic.List[System.IO.DirectoryInfo]
            $excludedFolders = New-Object System.Collections.Generic.HashSet[string]
            $excludedFiles = 0
            
            function Process-Directory {
                param([System.IO.DirectoryInfo]$Directory)
                try {
                    $items = $Directory.GetFileSystemInfos()
                    foreach ($item in $items) {
                        # Check if item is a directory or file
                        $isDirectory = $item -is [System.IO.DirectoryInfo]
                        
                        if (Test-ShouldExclude -Item $item -ExcludeFolders $ExcludeFolders -ExcludeFilePatterns $ExcludeFilePatterns -ProjectPath $ProjectPath) {
                            if ($isDirectory) {
                                [void]$excludedFolders.Add($item.FullName)
                            }
                            $excludedFiles++
                            continue
                        }
                        
                        if ($isDirectory) {
                            $subDir = [System.IO.DirectoryInfo]$item
                            $filesBefore = $filesToZip.Count
                            $foldersBefore = $foldersToZip.Count
                            Process-Directory -Directory $subDir
                            
                            # Check if directory is empty (no files or folders were added during recursive processing)
                            if ($filesToZip.Count -eq $filesBefore -and $foldersToZip.Count -eq $foldersBefore) {
                                $foldersToZip.Add($subDir)
                            }
                        } else {
                            $fileInfo = [System.IO.FileInfo]$item
                            if ($fileInfo.Exists) {
                                $filesToZip.Add($fileInfo)
                            }
                        }
                    }
                }
                catch {
                    Write-Warning "Error processing directory $($Directory.FullName): $($_.Exception.Message)"
                }
            }
            
            $rootDir = [System.IO.DirectoryInfo]$ProjectPath
            Process-Directory -Directory $rootDir
            
            return @{
                Files = $filesToZip
                Folders = $foldersToZip
                FoldersDeleted = $excludedFolders.Count
                FilesDeleted = $excludedFiles
            }
        }
        
        function New-ZipFromDirectory {
            param(
                [string]$SourcePath,
                [string]$ZipPath,
                [System.IO.Compression.CompressionLevel]$CompressionLevel,
                [string[]]$ExcludeFolders,
                [string[]]$ExcludeFilePatterns
            )
            
            $filesToZip = Get-FilesToZip -ProjectPath $SourcePath -ExcludeFolders $ExcludeFolders -ExcludeFilePatterns $ExcludeFilePatterns
            
            if ($filesToZip.Files.Count -eq 0 -and $filesToZip.Folders.Count -eq 0) {
                Write-Warning "No files found to zip in $SourcePath"
                return $filesToZip
            }
            
            $zip = [System.IO.Compression.ZipFile]::Open($ZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
            try {
                foreach ($file in $filesToZip.Files) {
                    if ($file.Exists) {
                        try {
                            $relativePath = $file.FullName.Substring($SourcePath.Length).TrimStart('\', '/')
                            [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $relativePath, $CompressionLevel) | Out-Null
                        }
                        catch {
                            Write-Warning "Failed to add file $($file.FullName): $($_.Exception.Message)"
                        }
                    }
                }
                foreach ($folder in $filesToZip.Folders) {
                    $relativePath = $folder.FullName.Substring($SourcePath.Length).TrimStart('\', '/')
                    if (-not [string]::IsNullOrWhiteSpace($relativePath)) {
                        try {
                            $zip.CreateEntry("$relativePath/") | Out-Null
                        }
                        catch {
                            Write-Warning "Failed to add folder $($folder.FullName): $($_.Exception.Message)"
                        }
                    }
                }
            }
            finally {
                $zip.Dispose()
            }
            
            return $filesToZip
        }
        
        $projectName = $project.Name
        $projectPath = $project.FullName
        $zipFilePath = Join-Path $OutputFolder "$projectName.zip"
        
        $projectStartTime = Get-Date
        $projectData = @{
            Name = $projectName
            StartTime = $projectStartTime
            EndTime = $null
            Duration = $null
            Success = $false
            ErrorMessage = $null
            FilesZipped = 0
            FoldersZipped = 0
            ZipSizeMB = 0
            FoldersDeleted = 0
            FilesDeleted = 0
        }
        
        Write-Host "[$projectName] Starting..." -ForegroundColor Cyan
        
        try {
            if (Test-Path $zipFilePath) {
                Remove-Item $zipFilePath -Force
            }
            
            Write-Host "[$projectName] Scanning and filtering files..." -ForegroundColor Gray
            $result = New-ZipFromDirectory -SourcePath $projectPath -ZipPath $zipFilePath -CompressionLevel $compressionLevelEnum -ExcludeFolders $excludeFolders -ExcludeFilePatterns $excludeFilePatterns
            
            $projectData.FilesZipped = $result.Files.Count
            $projectData.FoldersZipped = $result.Folders.Count
            $projectData.FoldersDeleted = $result.FoldersDeleted
            $projectData.FilesDeleted = $result.FilesDeleted
            
        $zipSize = (Get-Item $zipFilePath).Length / 1MB
            $projectData.ZipSizeMB = [math]::Round($zipSize, 2)
            
            $projectEndTime = Get-Date
            $projectData.EndTime = $projectEndTime
            $projectData.Duration = ($projectEndTime - $projectStartTime).TotalSeconds
            $projectData.Success = $true
            
            Write-Host "[$projectName] ✓ Completed: $($projectData.ZipSizeMB) MB, $($projectData.FilesZipped) files in $([math]::Round($projectData.Duration, 2))s" -ForegroundColor Green
    }
    catch {
            $projectEndTime = Get-Date
            $projectData.EndTime = $projectEndTime
            $projectData.Duration = ($projectEndTime - $projectStartTime).TotalSeconds
            $projectData.Success = $false
            $projectData.ErrorMessage = $_.Exception.Message
            $projectData.ErrorDetails = $_.Exception.ToString()
            
            Write-Host "[$projectName] ✗ ERROR: $($_.Exception.Message)" -ForegroundColor Red
        }
        
        return $projectData
    } -ThrottleLimit $MaxParallelJobs | ForEach-Object {
        $projectData = $_
        if ($projectData.Success) {
            $script:processSummary.SuccessfulProjects++
            $script:processSummary.TotalFilesZipped += $projectData.FilesZipped
            $script:processSummary.TotalFoldersZipped += $projectData.FoldersZipped
            $script:processSummary.TotalSizeMB += $projectData.ZipSizeMB
        } else {
            $script:processSummary.FailedProjects++
        }
        $script:processSummary.Projects += $projectData
    }
} else {
    Write-Host "Using sequential processing (PowerShell 5.1)..." -ForegroundColor Yellow
    foreach ($project in $projectFolders) {
        $projectData = Compress-Project -Project $project -OutputFolder $OutputFolder -ExcludeFolders $excludeFolders -ExcludeFilePatterns $excludeFilePatterns -CompressionLevel $compressionLevelEnum
        
        if ($projectData.Success) {
            $script:processSummary.SuccessfulProjects++
            $script:processSummary.TotalFilesZipped += $projectData.FilesZipped
            $script:processSummary.TotalFoldersZipped += $projectData.FoldersZipped
            $script:processSummary.TotalSizeMB += $projectData.ZipSizeMB
        } else {
            $script:processSummary.FailedProjects++
        }
        $script:processSummary.Projects += $projectData
    }
}

$script:processSummary.EndTime = Get-Date
$script:processSummary.TotalDuration = ($script:processSummary.EndTime - $script:processSummary.StartTime).TotalSeconds

Write-Host "`n========================================" -ForegroundColor Green
Write-Host "COMPLETED: All projects processed" -ForegroundColor Green
Write-Host "Location: $OutputFolder" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Green

# Generate summary log file
$logFileName = "ZipProcess_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
$logFilePath = Join-Path $OutputFolder $logFileName

$logContent = @"
========================================
ZIP PROCESS SUMMARY REPORT
========================================
Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
Process Duration: $([math]::Round($script:processSummary.TotalDuration, 2)) seconds ($([math]::Round($script:processSummary.TotalDuration / 60, 2)) minutes)

OVERALL STATISTICS
========================================
Total Projects: $($script:processSummary.TotalProjects)
Successful: $($script:processSummary.SuccessfulProjects)
Failed: $($script:processSummary.FailedProjects)
Total Files Zipped: $($script:processSummary.TotalFilesZipped)
Total Folders Zipped: $($script:processSummary.TotalFoldersZipped)
Total Size: $([math]::Round($script:processSummary.TotalSizeMB, 2)) MB

PROJECT DETAILS
========================================
"@

foreach ($proj in $script:processSummary.Projects) {
    $logContent += @"

Project: $($proj.Name)
Status: $(if ($proj.Success) { 'SUCCESS' } else { 'FAILED' })
Duration: $([math]::Round($proj.Duration, 2)) seconds
Start Time: $($proj.StartTime.ToString('yyyy-MM-dd HH:mm:ss'))
End Time: $($proj.EndTime.ToString('yyyy-MM-dd HH:mm:ss'))
"@
    
    if ($proj.Success) {
        $logContent += @"
Files Zipped: $($proj.FilesZipped)
Folders Zipped: $($proj.FoldersZipped)
Zip Size: $($proj.ZipSizeMB) MB
Folders Deleted: $($proj.FoldersDeleted)
Files Deleted: $($proj.FilesDeleted)
"@
    } else {
        $logContent += @"
ERROR MESSAGE: $($proj.ErrorMessage)
ERROR DETAILS:
$($proj.ErrorDetails)
"@
    }
    
    $logContent += "`n----------------------------------------`n"
}

if ($script:processSummary.FailedProjects -gt 0) {
    $logContent += @"

ERROR SUMMARY
========================================
"@
    foreach ($proj in $script:processSummary.Projects | Where-Object { -not $_.Success }) {
        $logContent += @"
- $($proj.Name): $($proj.ErrorMessage)
"@
    }
}

$logContent += @"

EXCLUSION LIST
========================================
Excluded Folders ($($excludeFolders.Count) patterns):
$($excludeFolders -join ', ')

Excluded File Patterns ($($excludeFilePatterns.Count) patterns):
$($excludeFilePatterns -join ', ')

========================================
END OF REPORT
========================================
"@

$logContent | Out-File -FilePath $logFilePath -Encoding UTF8

Write-Host "`nSummary log created: $logFileName" -ForegroundColor Cyan
Write-Host "Location: $logFilePath" -ForegroundColor Cyan

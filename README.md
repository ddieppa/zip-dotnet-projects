# Zip-DotNetProjects.ps1

A PowerShell script designed to compress multiple .NET project folders into individual ZIP archives, automatically excluding build outputs, IDE files, and other unnecessary files. Perfect for creating clean project backups or preparing projects for distribution.

## Features

- **Automatic Project Detection**: Scans a folder and creates separate ZIP files for each subdirectory (project)
- **Smart Exclusion**: Automatically excludes build outputs, IDE files, version control folders, and other unnecessary files
- **Parallel Processing**: Supports parallel processing on PowerShell 7+ for faster compression of multiple projects
- **Flexible Compression**: Choose between Fastest, Optimal, or NoCompression levels
- **Comprehensive Reporting**: Generates detailed summary reports with statistics for each project
- **Error Handling**: Robust error handling with detailed error messages and warnings
- **Auto Output Management**: Automatically creates output folder and handles naming conflicts

## Requirements

- **PowerShell**: Version 5.1 or higher (PowerShell 7+ recommended for parallel processing)
- **.NET Framework**: System.IO.Compression.FileSystem assembly (included with Windows)
- **Permissions**: Read access to source folders and write access to output location

## Parameters

### `-ProjectsFolder` (Optional)
Path to the folder containing project folders to zip.

**Default Behavior**: If not provided, the script will prompt you to enter the path interactively.

**Example**:
```powershell
-ProjectsFolder "C:\MyProjects"
```

### `-OutputFolder` (Optional)
Path where the ZIP files will be created.

**Default Behavior**: If not provided, creates a folder named `{ProjectsFolderName}_zipped` in the same parent directory as the projects folder.

**Example**:
```powershell
-OutputFolder "C:\Backups\ZippedProjects"
```

### `-MaxParallelJobs` (Optional)
Maximum number of projects to process in parallel (PowerShell 7+ only).

**Default Behavior**: Automatically uses the minimum of your CPU core count and 8.

**Example**:
```powershell
-MaxParallelJobs 4
```

### `-CompressionLevel` (Optional)
Compression level to use when creating ZIP files.

**Valid Values**:
- `Fastest` (default) - Fastest compression, larger file size
- `Optimal` - Balanced compression and speed
- `NoCompression` - No compression, fastest but largest files

**Example**:
```powershell
-CompressionLevel Optimal
```

## Usage Examples

### Basic Usage (Interactive)
Run the script without parameters and follow the prompts:

```powershell
.\Zip-DotNetProjects.ps1
```

### Specify Projects Folder Only
The output folder will be created automatically:

```powershell
.\Zip-Projects.ps1 -ProjectsFolder "D:\work\precocity\projects"
```

### Specify Both Folders
```powershell
.\Zip-Projects.ps1 -ProjectsFolder "C:\MyProjects" -OutputFolder "C:\Backups"
```

### With Custom Compression Level
```powershell
.\Zip-Projects.ps1 -ProjectsFolder "C:\MyProjects" -OutputFolder "C:\Backups" -CompressionLevel Optimal
```

### With Parallel Processing (PowerShell 7+)
```powershell
.\Zip-Projects.ps1 -ProjectsFolder "C:\MyProjects" -OutputFolder "C:\Backups" -MaxParallelJobs 4
```

### Complete Example with All Parameters
```powershell
.\Zip-Projects.ps1 `
    -ProjectsFolder "D:\work\projects" `
    -OutputFolder "D:\work\backups" `
    -MaxParallelJobs 6 `
    -CompressionLevel Optimal
```

## Excluded Items

The script automatically excludes the following to keep ZIP files clean and small:

### Excluded Folders
- **Build Outputs**: `bin`, `obj`, `Debug`, `Release`, `x64`, `x86`, `AnyCPU`, `ARM`, `ARM64`
- **IDE Folders**: `.vs`, `.vscode`, `.idea`, `.vsidx`
- **Package Managers**: `packages`, `node_modules`, `.nuget`, `NuGetPackages`
- **Version Control**: `.git`, `.svn`, `.hg`, `.bzr`
- **Test Results**: `TestResults`, `coverage`, `coveragereport`, `.axoCover`, `.coverage`
- **Logs and Caches**: `logs`, `_ReSharper.Caches`, `artifacts`, `.cache`, `.temp`
- **Build Artifacts**: `PublishProfiles`, `publish`, `publishoutput`, `AppPackages`, `BundleArtifacts`, `AppxPackages`
- **Other**: `.localhistory`, `.history`, `Backup`, `backup`, `Temp`, `temporary`

### Excluded File Patterns
- **IDE Files**: `*.log`, `*.user`, `*.suo`, `*.userosscache`, `*.sln.docstates`
- **Temporary Files**: `*.cache`, `*.tmp`, `*.temp`, `*.bak`, `*.backup`, `*.swp`, `*.swo`, `*~`, `*.orig`
- **System Files**: `Thumbs.db`, `.DS_Store`, `desktop.ini`
- **Build Outputs**: `*.pdb`, `*.ilk`, `*.exp`, `*.lib`, `*.obj`, `*.exe`, `*.dll`
- **Package Files**: `*.winmd`, `*.appx`, `*.appxbundle`, `*.msix`, `*.msixbundle`, `*.appxupload`, `*.msixupload`

## Output

### Console Output
The script provides real-time progress information:
- Project processing status
- File and folder counts
- Compression statistics
- Error messages and warnings

### ZIP Files
Each project folder is compressed into a separate ZIP file named `{ProjectFolderName}.zip` in the output folder.

### Summary Report
After processing, a detailed summary log file is created:
- **Filename Format**: `ZipProcess_YYYYMMDD_HHMMSS.log`
- **Location**: Same as output folder
- **Contents**:
  - Overall statistics (total projects, success/failure counts, total size)
  - Per-project details (duration, files zipped, zip size, excluded items)
  - Complete exclusion list

## How It Works

1. **Validation**: Checks that the projects folder exists
2. **Output Setup**: Creates or finds available output folder name
3. **Project Discovery**: Scans for subdirectories (each treated as a project)
4. **File Collection**: Recursively scans each project, excluding unwanted files/folders
5. **Compression**: Creates ZIP files using System.IO.Compression
6. **Reporting**: Generates summary report with statistics

## Performance

- **Sequential Mode** (PowerShell 5.1): Processes projects one at a time
- **Parallel Mode** (PowerShell 7+): Processes multiple projects simultaneously
  - Default: Uses CPU core count (max 8)
  - Customizable via `-MaxParallelJobs` parameter

## Error Handling

The script includes comprehensive error handling:
- Validates input paths before processing
- Continues processing other projects if one fails
- Logs detailed error information in the summary report
- Displays warnings for common issues (missing files, permission errors)

## Notes

- The script processes each **subdirectory** in the projects folder as a separate project
- Empty projects will create empty ZIP files (or ZIP files with only empty folders)
- If the output folder already exists, a numeric suffix is automatically appended (`_1`, `_2`, etc.)
- File and folder exclusion is case-insensitive
- The script preserves directory structure within each ZIP file

## Troubleshooting

### Empty ZIP Files
If ZIP files are empty, check:
- Are there any source files in the project folders?
- Are all files being excluded by the exclusion patterns?
- Check the summary log for warnings about missing files

### Permission Errors
Ensure you have:
- Read access to all project folders
- Write access to the output folder location
- Permission to create files in the output directory

### Performance Issues
- Use PowerShell 7+ for parallel processing
- Adjust `-MaxParallelJobs` based on your system
- Use `Fastest` compression for better speed
- Consider processing fewer projects at once

## License

This script is provided as-is for personal and commercial use.

## Author

Created for efficient .NET project archiving and distribution.


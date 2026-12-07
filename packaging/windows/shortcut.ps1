param([switch]$Remove)

$ErrorActionPreference = 'Stop'
$listener = Join-Path $PSScriptRoot 'bin\grab-shortcut.exe'
if (!$Remove -and !(Test-Path -LiteralPath $listener -PathType Leaf)) {
    throw "Grab's shortcut listener was not found. Keep this script beside the bin directory."
}

$registry = [Microsoft.Win32.Registry]::CurrentUser
$key = 'Software\Microsoft\Windows\CurrentVersion\Run'
$name = 'GrabScreenshotShortcut'
$run = if ($Remove) { $registry.OpenSubKey($key, $true) } else { $registry.CreateSubKey($key) }
try {
    $installedPaths = @($listener)
    if ($run) {
        $previous = $run.GetValue($name)
        if ($previous) {
            $installedPaths += $previous.Trim('"')
        }
    }

    Get-Process -Name grab-shortcut -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -in $installedPaths } |
        ForEach-Object {
            Stop-Process -InputObject $_
            $_.WaitForExit()
        }

    if ($Remove) {
        if ($run) {
            $run.DeleteValue($name, $false)
        }
    } else {
        Start-Process -FilePath $listener
        $run.SetValue($name, ('"{0}"' -f $listener))
    }
} finally {
    if ($run) {
        $run.Dispose()
    }
}

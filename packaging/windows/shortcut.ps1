param([switch]$Remove)

$ErrorActionPreference = 'Stop'
$listener = Join-Path $PSScriptRoot 'bin\grab-shortcut.exe'
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$name = 'GrabScreenshotShortcut'
$previous = Get-ItemPropertyValue -Path $key -Name $name -ErrorAction SilentlyContinue
$installedPaths = @($listener)
if ($previous) {
    $installedPaths += $previous.Trim('"')
}

if (!$Remove -and !(Test-Path -LiteralPath $listener -PathType Leaf)) {
    throw "Grab's shortcut listener was not found. Keep this script beside the bin directory."
}

Get-Process -Name grab-shortcut -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -in $installedPaths } |
    ForEach-Object {
        Stop-Process -InputObject $_
        $_.WaitForExit()
    }

if ($Remove) {
    if ($previous) {
        Remove-ItemProperty -Path $key -Name $name
    }
} else {
    if (!(Test-Path -LiteralPath $key)) {
        New-Item -Path $key | Out-Null
    }
    Start-Process -FilePath $listener
    Set-ItemProperty -Path $key -Name $name -Value ('"{0}"' -f $listener)
}

param([switch]$Remove)

$ErrorActionPreference = 'Stop'
$grab = Join-Path $PSScriptRoot 'bin\grab-desktop.exe'
$registry = [Microsoft.Win32.Registry]::CurrentUser
$shellKeys = @('Software\Classes\*\shell\GrabUpload', 'Software\Classes\Directory\shell\GrabUpload')

if (!$Remove -and !(Test-Path -LiteralPath $grab -PathType Leaf)) {
    throw "Grab was not found at $grab. Keep this script beside the bin directory."
}

foreach ($key in $shellKeys) {
    if ($Remove) {
        $registry.DeleteSubKeyTree($key, $false)
    } else {
        $verb = $registry.CreateSubKey($key)
        try {
            $verb.SetValue('', 'Upload and copy link with Grab')
            $verb.SetValue('MultiSelectModel', 'Single')
        } finally {
            $verb.Dispose()
        }
        $command = $registry.CreateSubKey("$key\command")
        try {
            $command.SetValue('', ('"{0}" upload -- "%1"' -f $grab))
        } finally {
            $command.Dispose()
        }
    }
}

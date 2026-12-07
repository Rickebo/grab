param([Parameter(Mandatory)][string]$Path)

$ErrorActionPreference = 'Stop'
$shell = New-Object -ComObject Shell.Application
$folder = $shell.NameSpace((Split-Path -LiteralPath $Path))
$item = $folder.ParseName([System.IO.Path]::GetFileName($Path))
$verb = $item.Verbs() | Where-Object { $_.Name.Replace('&', '') -eq 'Upload and copy link with Grab' }
if (!$verb) {
    throw "File Explorer did not expose the Grab action for $Path. Available actions: $($item.Verbs() | ForEach-Object Name)"
}
$verb.DoIt()

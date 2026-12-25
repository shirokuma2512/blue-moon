param(
    [Parameter(Mandatory)] [string] $Destination,
    [string] $DumpExe = 'mysqldump.exe',
    [string] $LoginPath = 'bluemoon_backup',
    [ValidatePattern('^[A-Za-z_][A-Za-z0-9_]{0,63}$')]
    [string] $Database = 'bluemoon'
)

$ErrorActionPreference = 'Stop'
$folder = New-Item -Path $Destination -ItemType Directory -Force
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$base = Join-Path $folder.FullName "$Database-$stamp-$([Guid]::NewGuid().ToString('N').Substring(0,8))"
$partial = "$base.partial"
try {
    & $DumpExe "--login-path=$LoginPath" --single-transaction --no-tablespaces --set-gtid-purged=OFF --default-character-set=utf8mb4 "--result-file=$partial" --databases $Database
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $partial) -or (Get-Item -LiteralPath $partial).Length -eq 0) {
        throw 'MySQL không tạo được bản sao lưu hợp lệ.'
    }
    Move-Item -LiteralPath $partial -Destination "$base.sql"
    Write-Output "$base.sql"
} finally {
    if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial }
}

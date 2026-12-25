param(
    [ValidatePattern('^[A-Za-z_][A-Za-z0-9_]{0,63}$')]
    [string]$Database = 'bluemoon',
    [string]$DbUser = 'bluemoon_app',
    [ValidatePattern('^[A-Za-z0-9.-]+$')]
    [string]$DbHost = 'localhost',
    [ValidateRange(1,65535)]
    [int]$Port = 3306,
    [string]$Java = 'java',
    [switch]$InitAdmin
)

# Mỗi tiến trình BlueMoon được chỉ định đúng một schema. TTL của bí mật là lần chạy này.
$ErrorActionPreference = 'Stop'
$classes = Join-Path $PSScriptRoot 'target\classes'
$dependencies = Join-Path $PSScriptRoot 'target\dependency'
if (!(Test-Path -LiteralPath (Join-Path $classes 'bluemoon\App.class'))) {
    throw 'Hãy chạy mvn package dependency:copy-dependencies tại thư mục BlueMoon.'
}
if (!(Get-ChildItem -LiteralPath $dependencies -Filter 'mysql-connector-j-*.jar' -ErrorAction SilentlyContinue)) {
    throw 'Thiếu MySQL Connector/J. Hãy chạy mvn package dependency:copy-dependencies.'
}
$secret = Read-Host "Mật khẩu MySQL của $DbUser cho $Database" -AsSecureString
if (!$secret.Length) { $secret.Dispose(); throw 'Chưa nhập mật khẩu MySQL.' }
$previous = @{
    URL = $env:BLUEMOON_DB_URL
    USER = $env:BLUEMOON_DB_USER
    PASSWORD = $env:BLUEMOON_DB_PASSWORD
}
try {
    $env:BLUEMOON_DB_URL = "jdbc:mysql://${DbHost}:${Port}/${Database}?characterEncoding=UTF-8&connectTimeout=4000&socketTimeout=5000"
    $env:BLUEMOON_DB_USER = $DbUser
    $env:BLUEMOON_DB_PASSWORD = [pscredential]::new($DbUser, $secret).GetNetworkCredential().Password
    $arguments = @('-cp', "$classes;$dependencies\*", 'bluemoon.App')
    if ($InitAdmin) { $arguments += '--init-admin' }
    & $Java @arguments
    if ($LASTEXITCODE -ne 0) { throw "BlueMoon kết thúc với mã $LASTEXITCODE." }
} finally {
    $env:BLUEMOON_DB_URL = $previous.URL
    $env:BLUEMOON_DB_USER = $previous.USER
    $env:BLUEMOON_DB_PASSWORD = $previous.PASSWORD
    $secret.Dispose()
}

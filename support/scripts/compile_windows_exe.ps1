$ErrorActionPreference = 'Stop'
Push-Location (Join-Path $PSScriptRoot '..\..\app')
try {
    fvm flutter pub get
    if ($LASTEXITCODE) { throw 'Dependency resolution failed' }
    fvm flutter build windows
    if ($LASTEXITCODE) { throw 'Windows build failed' }
    iscc (Join-Path $PSScriptRoot 'localsendup_beta.iss')
    if ($LASTEXITCODE) { throw 'Installer build failed' }
} finally {
    Pop-Location
}

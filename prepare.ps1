param([string]$Target = "$PSScriptRoot\dist")
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    npm.cmd ci --no-audit --no-fund
    if ($LASTEXITCODE) { throw "npm ci failed" }
    $version = '1.0.4370.26'
    $source = "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/$version/microsoft.web.webview2.$version.nupkg"
    if (!(Test-Path 'webview.zip')) {
        curl.exe --fail --location --retry 2 -o webview.zip $source
        if ($LASTEXITCODE) { throw "Could not download WebView2 SDK" }
    }
    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath webview.zip).Hash
    if ($hash -ne '1C0DACAC84B70109B3FD42F90C53A0BA942ABC3A87590D7A4E0CCD86E4A06CF4') { throw 'Unexpected WebView2 package' }
    Expand-Archive webview.zip -DestinationPath sdk -Force
    & "$PSScriptRoot\build.ps1" -Target $Target -Deps $PSScriptRoot
} finally { Pop-Location }

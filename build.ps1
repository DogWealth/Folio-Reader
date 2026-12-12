param([string]$Target = "$PSScriptRoot\dist",[string]$Deps = "$PSScriptRoot",[switch]$Quick)
$ErrorActionPreference = 'Stop'
$lib = "$Target\Folio\lib"
$app = "$Target\Folio\app"
$mods = "$Deps\node_modules"
$exe = "$Target\知页 Folio.exe"
New-Item -ItemType Directory -Force -Path $lib,$app | Out-Null
if (!$Quick) {
    Copy-Item "$Deps\sdk\lib\net462\Microsoft.Web.WebView2.Core.dll","$Deps\sdk\lib\net462\Microsoft.Web.WebView2.WinForms.dll","$Deps\sdk\runtimes\win-x64\native\WebView2Loader.dll" $lib -Force
    $cli = Get-Command codex.exe -ErrorAction SilentlyContinue
    if ($cli) { [IO.File]::WriteAllText("$lib\cli.txt",$cli.Source) }
    $refs = 'System.Web.Extensions.dll','System.Security.dll','System.Net.Http.dll',"$lib\Microsoft.Web.WebView2.Core.dll","$lib\Microsoft.Web.WebView2.WinForms.dll"
    & "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /codepage:65001 /target:winexe /optimize+ /platform:x64 "/win32manifest:$PSScriptRoot\folio.manifest" "/win32icon:$PSScriptRoot\Folio.ico" "/reference:$($refs -join ',')" "/out:$exe" "$PSScriptRoot\Folio.cs" "$PSScriptRoot\KnowledgeStore.cs"
    if ($LASTEXITCODE) { throw 'Build failed' }
    foreach ($sub in 'cmaps','standard_fonts','wasm','iccs'){ Copy-Item "$mods\pdfjs-dist\$sub" $app -Recurse -Force }
    Copy-Item "$mods\pdfjs-dist\build\pdf.worker.min.mjs" "$app\worker.js"
    Copy-Item "$mods\@fontsource-variable\inter\files\inter-latin-wght-normal.woff2" "$app\inter.woff2"
    Copy-Item "$mods\katex\dist\fonts" $app -Recurse -Force
    Copy-Item "$mods\katex\dist\katex.min.css" $app
    $legal = "$Target\Folio\licenses"
    New-Item -ItemType Directory -Force -Path $legal | Out-Null
    foreach ($dep in 'pdfjs-dist','katex','lucide','marked','dompurify','@fontsource-variable\inter'){
        $file = Get-ChildItem "$mods\$dep\LICENSE*" | Select-Object -First 1
        if ($file) { Copy-Item $file.FullName "$legal\$($dep.Split('\')[-1]).txt" }
    }
    Copy-Item "$Deps\sdk\LICENSE.txt" "$legal\WebView2.txt"
    Copy-Item "$Deps\sdk\NOTICE.txt" "$legal\WebView2-Notice.txt"
}
Copy-Item "$PSScriptRoot\index.html","$PSScriptRoot\style.css" $app -Force
$env:NODE_PATH=$mods
& "$mods\.bin\esbuild.cmd" "$PSScriptRoot\main.js" --bundle --format=esm --target=chrome135 --minify "--outfile=$app\main.js"
if ($LASTEXITCODE) { throw 'Bundle failed' }

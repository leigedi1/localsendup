# Windows x64 build for a checkout with non-ASCII characters in its path.
# Run after dependency resolution. Directory junctions work without Developer Mode.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$env:FLUTTER_ROOT = Join-Path $root 'support/submodules/flutter'
$env:Path = "$env:FLUTTER_ROOT\bin;$env:Path"
Push-Location (Join-Path $root 'app')
try {
    $plugins = (Get-Content -LiteralPath '.flutter-plugins-dependencies' -Raw -Encoding utf8 | ConvertFrom-Json).plugins
    foreach ($platform in 'windows', 'linux') {
        $dir = "$platform/flutter/ephemeral/.plugin_symlinks"
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        foreach ($plugin in $plugins.$platform) {
            $link = Join-Path $dir $plugin.name
            if (!(Test-Path -LiteralPath $link)) {
                New-Item -ItemType Junction -Path $link -Target (Resolve-Path -LiteralPath $plugin.path).Path | Out-Null
            }
        }
    }

    $makecat = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin\*\x64\makecat.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
    if ($makecat) {
        Push-Location 'windows/driver'
        try {
            & $makecat.FullName -v 'localsendup_aoa.cdf'
            if ($LASTEXITCODE) { throw 'makecat.exe failed to regenerate localsendup_aoa.cat.' }
        } finally {
            Pop-Location
        }
    }

    Remove-Item -LiteralPath 'build/flutter_assets' -Recurse -Force -ErrorAction SilentlyContinue
    flutter build windows --release --config-only --no-pub --tree-shake-icons --split-debug-info=build/symbols/windows
    if ($LASTEXITCODE) { throw 'Flutter configuration failed.' }

    # gen_snapshot cannot open a kernel file through some Windows code pages.
    # Only the Flutter backend needs the alias. Keep CMake's source path stable.
    if ($root -match '[^\x00-\x7f]') {
        $aliasPath = Join-Path $env:TEMP 'localsendup-src'
        if (Test-Path -LiteralPath $aliasPath) {
            $item = Get-Item -LiteralPath $aliasPath
            if ($item.LinkType -ne 'Junction' -or $root -notin $item.Target) {
                throw "A different checkout already uses $aliasPath"
            }
        } else {
            New-Item -ItemType Junction -Path $aliasPath -Target $root | Out-Null
        }
        $config = (Resolve-Path 'windows/flutter/ephemeral/generated_config.cmake').Path
        $text = [IO.File]::ReadAllText($config)
        $old = 'PROJECT_DIR=' + "$root\app".Replace('\', '\\')
        $new = 'PROJECT_DIR=' + "$aliasPath\app".Replace('\', '\\')
        if (!$text.Contains($old)) { throw "Missing PROJECT_DIR in $config" }
        [IO.File]::WriteAllText($config, $text.Replace($old, $new))
    }

    $build = 'build/windows/x64'
    $cmake = (Select-String -LiteralPath "$build/CMakeCache.txt" -Pattern '^CMAKE_COMMAND:INTERNAL=(.*)$').Matches[0].Groups[1].Value
    & $cmake --build $build --config Release --target INSTALL --parallel 5
    if ($LASTEXITCODE) { throw 'Windows build failed.' }
    # Windows Flutter can copy the full font despite --tree-shake-icons.
    # Only subset the stock font, using the kernel that produced this exact AOT binary.
    $data = 'build/windows/x64/runner/Release/data'
    $font = "$data/flutter_assets/fonts/MaterialIcons-Regular.otf"
    $cache = "$env:FLUTTER_ROOT/bin/cache"
    $tools = "$cache/artifacts/engine/windows-x64"
    $stock = "$cache/artifacts/material_fonts/MaterialIcons-Regular.otf"
    if ((Get-FileHash $font).Hash -eq (Get-FileHash $stock).Hash) {
        $hash = (Get-FileHash "$data/app.so").Hash
        $kernel = Get-ChildItem '.dart_tool/flutter_build/*/release_bundle_windows-x64_assets.stamp' |
            ForEach-Object { $_.DirectoryName } |
            Where-Object { (Test-Path "$_/app.so") -and (Get-FileHash "$_/app.so").Hash -eq $hash } |
            Select-Object -First 1
        if (!$kernel) { throw 'No matching Windows release kernel.' }
        $uri = 'package:flutter/src/widgets/icon_data.dart'
        $json = & "$cache/dart-sdk/bin/dart.exe" "$tools/const_finder.dart.snapshot" --kernel-file "$kernel/app.dill" --class-library-uri $uri --class-name IconData --annotation-class-name _StaticIconProvider --annotation-class-library-uri $uri
        if ($LASTEXITCODE) { throw 'Icon scan failed.' }
        $icons = ($json -join "`n") | ConvertFrom-Json
        $points = $icons.constantInstances | Where-Object fontFamily -eq MaterialIcons | Select-Object -ExpandProperty codePoint -Unique
        if (!$icons.nonConstantLocations.Count -and $points.Count -gt 0) {
            ($points -join ' ') | & "$tools/font-subset.exe" "$kernel/material-subset.otf" $stock
            if ($LASTEXITCODE) { throw 'Icon subset failed.' }
            Copy-Item -LiteralPath "$kernel/material-subset.otf" -Destination $font -Force
            Write-Host "Retained $($points.Count) Material icons."
        }
    }
} finally {
    Pop-Location
}

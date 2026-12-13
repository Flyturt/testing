param([Parameter(Mandatory=$true)][string]$SourceDirectory)
$ErrorActionPreference = 'Stop'
$source = (Resolve-Path -LiteralPath $SourceDirectory).Path
$manifest = Get-Content -LiteralPath (Join-Path $source 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$slug = [string]$manifest.slug
$entry = [string]$manifest.entrypoint
if ($slug -cnotmatch '^[a-z0-9_]{2,23}$' -or $slug -in 'ifruit_store','now_playing' -or
    $slug -cne (Split-Path -Leaf $source) -or $slug -match '^(con|prn|aux|nul|com[1-9]|lpt[1-9])$') {
    throw 'Use a valid app slug matching the source folder.'
}
if ($manifest.runtime -cne 'exe' -or $entry -cnotmatch '^[A-Za-z0-9_]+\.exe$') {
    throw 'Expected an exe manifest with a simple executable name.'
}
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$files = @(Get-ChildItem -LiteralPath $source -File -Filter '*.cs' | Select-Object -ExpandProperty FullName)
if (!$files.Count) { throw 'No C# source files found.' }
$stage = Join-Path $PWD ("target\build-" + [guid]::NewGuid().ToString('N') + "\$slug")
New-Item -ItemType Directory -Path $stage | Out-Null
foreach ($file in 'manifest.json','layout.json') {
    Copy-Item -LiteralPath (Join-Path $source $file) -Destination $stage
}
$exe = Join-Path $stage $entry
& $compiler /nologo /nowarn:0649 /target:winexe /optimize+ /r:System.Web.Extensions.dll "/out:$exe" @files
if ($LASTEXITCODE) { throw 'Compilation failed.' }
$test = Start-Process -FilePath $exe -WorkingDirectory $stage -ArgumentList '--self-test' -WindowStyle Hidden -Wait -PassThru
if ($test.ExitCode) { throw 'Offline self-test failed.' }
New-Item -ItemType Directory -Force dist | Out-Null
$zip = Join-Path $PWD "dist\$slug.zip"
Compress-Archive -LiteralPath (Join-Path $stage 'manifest.json'),(Join-Path $stage 'layout.json'),$exe -DestinationPath $zip -Force
"Self-test passed. Staged app: $stage"
Get-FileHash -LiteralPath $zip -Algorithm SHA256

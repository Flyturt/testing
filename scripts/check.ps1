$ErrorActionPreference = "Stop"

Write-Host "Running iFruit Store scaffold & hygiene checks..." -ForegroundColor Cyan
python -m unittest discover -s tests -p "test_*.py" -v
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

if (Test-Path "host/Cargo.toml") {
    Write-Host "Running host Rust unit tests..." -ForegroundColor Cyan
    if (Get-Command link.exe -ErrorAction SilentlyContinue) {
        cargo test --manifest-path host/Cargo.toml
    } else {
        $vcvars = @(
            "C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools\VC\Auxiliary\Build\vcvars64.bat",
            "C:\Program Files\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat",
            "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
        ) | Where-Object { Test-Path $_ } | Select-Object -First 1
        if ($vcvars) {
            cmd /c "call `"$vcvars`" >nul && cargo test --manifest-path host/Cargo.toml"
        } else {
            cargo test --manifest-path host/Cargo.toml
        }
    }
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
}

Write-Host "All checks passed." -ForegroundColor Green

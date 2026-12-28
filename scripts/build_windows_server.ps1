# Build the standalone x64 server from the repository root or any working directory.
[CmdletBinding()]
param()
$ErrorActionPreference = "Stop"
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    $rc = Get-Command rc.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -First 1
    if (-not $rc) {
        $kits = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots").KitsRoot10
        $rc = Get-ChildItem (Join-Path $kits 'bin\10.*\x64\rc.exe') |
            Sort-Object { [version]$_.Directory.Parent.Name } -Descending |
            Select-Object -First 1 -ExpandProperty FullName
    }
    if (-not $rc) { throw "Install the x64 Windows SDK resource compiler." }
    $version = (Select-String '^version = "(\d+\.\d+\.\d+)"' web-server/Cargo.toml).Matches[0].Groups[1].Value
    $numbers = $version.Replace('.', ',') + ',0'
    $target = if ($env:CARGO_TARGET_DIR) { $env:CARGO_TARGET_DIR } else { 'target' }
    $out = New-Item -Force -ItemType Directory (Join-Path $target 'x86_64-pc-windows-msvc\release')
    $resource = Join-Path $out.FullName 'tovekpro.res'
    $source = Join-Path $out.FullName 'tovekpro.rc'
    @"
1 VERSIONINFO
FILEVERSION $numbers
PRODUCTVERSION $numbers
FILEOS 0x40004L
FILETYPE 0x1L
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "040904B0"
    BEGIN
      VALUE "CompanyName", "orazal12\0"
      VALUE "FileDescription", "TovekPro Luau Decompiler - Local HTTP Server\0"
      VALUE "FileVersion", "$version\0"
      VALUE "InternalName", "web-server\0"
      VALUE "OriginalFilename", "web-server.exe\0"
      VALUE "ProductName", "TovekPro\0"
      VALUE "ProductVersion", "$version\0"
    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x409, 1200
  END
END
"@ | Set-Content -Encoding ascii -LiteralPath $source
    & $rc /nologo /fo $resource $source
    if ($LASTEXITCODE -ne 0) { throw "Windows resource compiler failed." }
    $previous = $env:RUSTFLAGS
    try {
        $env:RUSTFLAGS = '-C target-feature=+crt-static'
        cargo rustc --locked --release --target x86_64-pc-windows-msvc -p web-server --bin web-server --config 'profile.release.codegen-units=16' --config 'profile.release.lto="thin"' -- -C "link-arg=$resource"
        if ($LASTEXITCODE -ne 0) { throw "Server build failed." }
    } finally {
        $env:RUSTFLAGS = $previous
    }
    Get-FileHash -Algorithm SHA256 (Join-Path $out.FullName 'web-server.exe')
} finally {
    Pop-Location
}

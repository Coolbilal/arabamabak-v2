# arabamabak-v2 dosyalarini yerel repoya acar. ASCII yazildi (Turkce karakter sorunu olmasin diye).
# Kullanim (PowerShell): .\kur.ps1
param(
  [string]$Zip  = "$HOME\Downloads\arabamabak-v2-dosyalar.zip",
  [string]$Repo = "$HOME\Documents\GitHub\arabamabak-v2"
)
$ErrorActionPreference = "Stop"
if (-not (Test-Path $Zip))  { Write-Host "Zip bulunamadi: $Zip"; exit 1 }
if (-not (Test-Path $Repo)) { Write-Host "Repo klasoru bulunamadi: $Repo"; exit 1 }
$tmp = Join-Path $env:TEMP ("av2_" + [guid]::NewGuid().ToString("N"))
Expand-Archive -Path $Zip -DestinationPath $tmp -Force
# zip icinde tek ust klasor varsa onun icine gir
$kok = $tmp
$alt = Get-ChildItem $tmp
if ($alt.Count -eq 1 -and $alt[0].PSIsContainer) { $kok = $alt[0].FullName }
Copy-Item -Path (Join-Path $kok "*") -Destination $Repo -Recurse -Force
Remove-Item $tmp -Recurse -Force
Set-Location $Repo
git status --short
Write-Host ""
Write-Host "Dosyalar eklendi. Simdi GitHub Desktop'u acip Commit ve Push yapabilirsin."

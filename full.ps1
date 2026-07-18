<#
.SYNOPSIS
    Ustanavlivaet avtozapusk patch termsrv.dll, sozdaet polzovatelya, ustanavlivaet sluzhbu EasyTier.
.DESCRIPTION
    - Kopiruet TermsrvPatcher.ps1 i papku EasyTier v C:\Users\Default\AppData\Roaming\Microsoft\Spelling
    - Sozdajot zadanie v planirovshchike dlya zapuska skripta pri zagruzke
    - Sozdajot lokalnogo polzovatelya s besrochnym parolem, dobavlyaet v gruppy i vklyuchaet RDP
    - Ustanavlivaet sluzhbu VPN (EasyTier) cherez WinSW (bez zapuska)
    - Perezagruzhaet kompyuter dlya primeneniya izmeneniy
.NOTES
    Trebuyutsya prava administratora.
#>

# Prinuditelno ystanavlivaetcya politika vyipolneniya Bypass dlya tekychego procesa bez voprosov
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force

# =====================================================
#  POVYSHENIE PRAV DO ADMINISTRATORA
# =====================================================
if (-NOT ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
    Write-Host "Zapusk ot imeni administratora..." -ForegroundColor Yellow
    Start-Process PowerShell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

# Vspomogatelnaya funkciya dlya vyhoda s oshibkoy
function Exit-WithError {
    param([string]$Message)
    Write-Host $Message -ForegroundColor Red
    Read-Host "Nazhmite Enter dlya vyhoda"
    exit 1
}

# =====================================================
#  CHAST 1 - KOPIROVANIE SKRIPTA I PAPKI EasyTier
# =====================================================

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

# 1. Kopiruet TermsrvPatcher.ps1
$sourceScript = Join-Path $scriptDir "TermsrvPatcher.ps1"
if (-not (Test-Path $sourceScript)) {
    Exit-WithError "OSHIBSKA: File TermsrvPatcher.ps1 ne najden v papke skripta!"
}

$targetDir = "C:\Users\Default\AppData\Roaming\Microsoft\Spelling"
if (-not (Test-Path $targetDir)) {
    New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
    Write-Host "Sozdana papka: $targetDir" -ForegroundColor Cyan
}

$targetScript = Join-Path $targetDir "TermsrvPatcher.ps1"
Copy-Item -Path $sourceScript -Destination $targetScript -Force
Write-Host "Skript skopirovan iz $sourceScript v $targetScript" -ForegroundColor Green

# 2. Kopiya papki EasyTier
$sourceEasyTier = Join-Path $scriptDir "EasyTier"
if (Test-Path $sourceEasyTier) {
    $targetEasyTier = Join-Path $targetDir "EasyTier"
    if (Test-Path $targetEasyTier) {
        Remove-Item -Path $targetEasyTier -Recurse -Force -ErrorAction SilentlyContinue
    }
    Copy-Item -Path $sourceEasyTier -Destination $targetEasyTier -Recurse -Force
    Write-Host "Papka EasyTier skopirovana iz $sourceEasyTier v $targetEasyTier" -ForegroundColor Green
} else {
    Write-Host "PREDUPREZHDENIE: Papka EasyTier ne najdena v papke skripta, propuskayu." -ForegroundColor Yellow
}

# =====================================================
#  SOZDANIE ZADANIYA V PLANIROVSHCHIKE
# =====================================================
$xmlContent = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Automatically patch termsrv.dll at boot for re-enabling concurrent remote desktop connections after Windows updates</Description>
    <URI>\TermsrvPatcher</URI>
  </RegistrationInfo>
  <Triggers>
    <BootTrigger>
      <Enabled>true</Enabled>
      <Delay>PT30S</Delay>
    </BootTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>SYSTEM</UserId>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <Duration>PT10M</Duration>
      <WaitTimeout>PT1H</WaitTimeout>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT1H</ExecutionTimeLimit>
    <Priority>7</Priority>
    <RestartOnFailure>
      <Interval>PT5M</Interval>
      <Count>10</Count>
    </RestartOnFailure>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe</Command>
      <Arguments>-NoProfile -ExecutionPolicy Bypass -File "C:\Users\Default\AppData\Roaming\Microsoft\Spelling\TermsrvPatcher.ps1"</Arguments>
    </Exec>
  </Actions>
</Task>
"@

$tempXml = Join-Path $env:TEMP "TermsrvPatcher.xml"
$xmlContent | Out-File -FilePath $tempXml -Encoding Unicode
Write-Host "Vremennyj XML sozdan: $tempXml" -ForegroundColor Cyan

$taskName = "TermsrvPatcher"
try {
    schtasks /delete /tn $taskName /f 2>$null
    schtasks /create /xml $tempXml /tn $taskName /f
    Write-Host "Zadacha '$taskName' uspeshno sozdana v planirovshchike." -ForegroundColor Green
}
catch {
    Write-Host "Oshibka pri sozdanii zadachi: $_" -ForegroundColor Red
}
finally {
    if (Test-Path $tempXml) { Remove-Item $tempXml -Force }
}

# =====================================================
#  CHAST 2 - SOZDANIE POLZOVATELYA I NASTROJKA RDP
# =====================================================

# --- NASTROJKI (izmenite pri neobhodimosti) ---
$Username = "Remote"          # <-- imya polzovatelya
$PasswordPlain = "Asdf1234"   # <-- parol
# -----------------------------------------------

Write-Host ""
Write-Host "====================================================="
Write-Host " Sozdanie polzovatelya i nastrojka udalennogo dostupa"
Write-Host "====================================================="

$SecurePassword = ConvertTo-SecureString $PasswordPlain -AsPlainText -Force

Write-Host "[1/5] Sozdanie/obnovlenie polzovatelya $Username..."
try {
    $existingUser = Get-LocalUser -Name $Username -ErrorAction SilentlyContinue
    if ($existingUser) {
        Write-Host "Polzovatel '$Username' uzhe sushchestvuet. Obnovlyaem parol..." -ForegroundColor Yellow
        Set-LocalUser -Name $Username -Password $SecurePassword -PasswordNeverExpires $true
    } else {
        New-LocalUser -Name $Username -Password $SecurePassword -FullName $Username -Description "Polzovatel dlya udalennogo dostupa" -PasswordNeverExpires -ErrorAction Stop
        Write-Host "Polzovatel uspeshno sozdan." -ForegroundColor Green
    }
}
catch {
    Exit-WithError "OSHIBSKA pri sozdanii/obnovlenii polzovatelya: $_"
}

Write-Host "[2/5] Ustanovka besrochnogo parolya..."
Set-LocalUser -Name $Username -PasswordNeverExpires $true -ErrorAction SilentlyContinue
Write-Host "Parol nikogda ne istekaet." -ForegroundColor Green

# Dobavit' v gryppy Remote Desktop Users cherez polychenie ob'ekta po SID
Write-Host "[3/5] Dobavlenie polzovatelya v gruppu Remote Desktop Users..."
$groupRdp = Get-LocalGroup -SID "S-1-5-32-555" -ErrorAction SilentlyContinue
if ($groupRdp) {
    Add-LocalGroupMember -Group $groupRdp -Member $Username -ErrorAction SilentlyContinue
    Write-Host "Dobavlen v gruppu Remote Desktop Users." -ForegroundColor Green
} else {
    Write-Host "PREDUPREZHDENIE: Gruppa Remote Desktop Users ne najdena (SID S-1-5-32-555)" -ForegroundColor Yellow
}

# Dobavit' v gryppy Administrators cherez polychenie ob'ekta po SID
Write-Host "[4/5] Dobavlenie polzovatelya v gruppu Administrators..."
$groupAdmin = Get-LocalGroup -SID "S-1-5-32-544" -ErrorAction SilentlyContinue
if ($groupAdmin) {
    Add-LocalGroupMember -Group $groupAdmin -Member $Username -ErrorAction SilentlyContinue
    Write-Host "Dobavlen v gruppu Administrators." -ForegroundColor Green
} else {
    Write-Host "PREDUPREZHDENIE: Gruppa Administrators ne najdena (SID S-1-5-32-544)" -ForegroundColor Yellow
}

Write-Host "[5/5] Vklyuchenie udalennogo rabochego stola i otkrytie porta 3389..."
try {
    Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server" -Name "fDenyTSConnections" -Value 0 -Type DWord -ErrorAction Stop
    Write-Host "Udaljonnyj rabochij stol vklyuchjon v reestre." -ForegroundColor Green
}
catch {
    Write-Host "OSHIBSKA pri vklyuchenii RDP v reestre: $_" -ForegroundColor Red
}

$ruleName = "Remote Desktop (TCP 3389)"
try {
    if (Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue) {
        Remove-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue
    }
    New-NetFirewallRule -DisplayName $ruleName -Direction Inbound -Action Allow -Protocol TCP -LocalPort 3389 -ErrorAction Stop
    Write-Host "Pravilo faervola sozdano (port 3389 otkryt)." -ForegroundColor Green
}
catch {
    Write-Host "PREDUPREZHDENIE: Ne udalos sozdat pravilo faervola: $_" -ForegroundColor Yellow
}

# =====================================================
#  CHAST 3 - USTANOVKA SLUZHBY VPN (EasyTier)
# =====================================================

$EASYTIER_DIR = Join-Path $targetDir "EasyTier"

# Proverka sushchestvovaniya papki
if (-not (Test-Path $EASYTIER_DIR -PathType Container)) {
    Exit-WithError "[OSHIBSKA] Papka $EASYTIER_DIR ne suschestvuet. Sozdajte eyo i skopiruyte tuda: WinSW-x64.exe, WinSW-x64.xml, easytier-core.exe i vse nuzhnye faly."
}

# Perehod v papku
Push-Location -Path $EASYTIER_DIR

try {
    # Proverka nalichiya neobhodimyh faylov
    if (-not (Test-Path "WinSW-x64.exe" -PathType Leaf)) {
        Exit-WithError "[OSHIBSKA] WinSW-x64.exe ne najden v $EASYTIER_DIR"
    }
    if (-not (Test-Path "easytier-core.exe" -PathType Leaf)) {
        Exit-WithError "[OSHIBSKA] easytier-core.exe ne najden v $EASYTIER_DIR. Ubedites, chto fayl skopirovan."
    }
    if (-not (Test-Path "WinSW-x64.xml" -PathType Leaf)) {
        Exit-WithError "[OSHIBSKA] WinSW-x64.xml ne najden v $EASYTIER_DIR. Neobhodimo imet konfiguratsionnyy fayl."
    }

    Write-Host "Ustanovka sluzhby VPN..."
    & .\WinSW-x64.exe install
    if ($LASTEXITCODE -ne 0) {
        Exit-WithError "[OSHIBSKA] Ne udalos' ustanovit' sluzhbu. Kod oshibki: $LASTEXITCODE"
    }
    Write-Host "Sluzhba ustanovlena. Posle perezagruzki ona budet dostupna." -ForegroundColor Green
}
finally {
    Pop-Location
}

# =====================================================
#  ZAVERSHENIE - PEREGRUZKA
# =====================================================
Write-Host ""
Write-Host "====================================================="
Write-Host " Gotovo! Polzovatel '$Username' nastroen."
Write-Host " Parol: $PasswordPlain"
Write-Host " Parol nikogda ne istekaet."
Write-Host " Udaljonnyj rabochij stol vklyuchjon (port 3389 otkryt)."
Write-Host " Sluzhba VPN ustanovlena (ne zapushchena)."
Write-Host " Skript budet avtomaticheski zapuskatjsya pri kazhdoj zagruzke."
Write-Host "====================================================="

Write-Host "Kompyuter budet perezagruzhen cherez 1 sekund dlya primeneniya izmeneniy..."
Start-Sleep -Seconds 1
Restart-Computer -Force
<# 
triagem_forense.ps1
02/05/2026 - 16:52
Yuri

Observações:

1. Deve ser executado como Administrador.
2. Algumas ferramentas anti-malware provavelmente vão considerar esse
script como malicioso. Desative-as antes de testar.
3. Deve ser executado no poweshell 7+
#>

$timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$outputDir = Join-Path -Path "." -ChildPath "triagem_$timestamp"

New-Item -ItemType Directory -Path $outputDir -Force | Out-Null

Write-Host "[+] Local: $outputDir"

# ------------------------------------------
# 1. Informação do Sistema
# ------------------------------------------
systeminfo | Out-File (Join-Path $outputDir "info_sistema.txt")

# ------------------------------------------
# 2. Processos e Serviços
# ------------------------------------------
Get-Process | Sort-Object CPU -Descending |
    Export-Csv (Join-Path $outputDir "processos.csv") -NoTypeInformation

Get-Service |
    Export-Csv (Join-Path $outputDir "servicos.csv") -NoTypeInformation

# ------------------------------------------
# 3. Rede
# ------------------------------------------
netstat -ano | Out-File (Join-Path $outputDir "netstat.txt")

Get-NetTCPConnection |
    Select-Object LocalAddress,LocalPort,RemoteAddress,RemotePort,State,OwningProcess |
    Export-Csv (Join-Path $outputDir "net_connections.csv") -NoTypeInformation

ipconfig /all | Out-File (Join-Path $outputDir "conf_rede.txt")
arp -a | Out-File (Join-Path $outputDir "arp.txt")
ipconfig /displaydns | Out-File (Join-Path $outputDir "cache_dns.txt")

# ------------------------------------------
# 4. Usuários
# ------------------------------------------
query user | Out-File (Join-Path $outputDir "usuarios_ativos.txt")

# ------------------------------------------
# 5. Tarefas Agendadas
# ------------------------------------------
schtasks /query /fo LIST /v | Out-File (Join-Path $outputDir "tarefas_agendadas.txt")

# ------------------------------------------
# 6. Autoruns
# ------------------------------------------
reg query HKLM\Software\Microsoft\Windows\CurrentVersion\Run | Out-File (Join-Path $outputDir "autoruns_hklm.txt")
reg query HKCU\Software\Microsoft\Windows\CurrentVersion\Run | Out-File (Join-Path $outputDir "autoruns_hkcu.txt")

# ------------------------------------------
# 7. WMI Persistence (CIM)
# ------------------------------------------
Get-CimInstance -Namespace root/subscription -ClassName __EventFilter |
    Out-File (Join-Path $outputDir "wmi_event_filters.txt")

Get-CimInstance -Namespace root/subscription -ClassName CommandLineEventConsumer |
    Out-File (Join-Path $outputDir "wmi_consumers.txt")

Get-CimInstance -Namespace root/subscription -ClassName __FilterToConsumerBinding |
    Out-File (Join-Path $outputDir "wmi_bindings.txt")

# ------------------------------------------
# 8. Prefetch
# ------------------------------------------
Copy-Item "C:\Windows\Prefetch\*" (Join-Path $outputDir "Prefetch") -Recurse -Force -ErrorAction SilentlyContinue

# ------------------------------------------
# 9. Histórico do PowerShell
# ------------------------------------------
$psHist = Join-Path $env:APPDATA "Microsoft\Windows\PowerShell\PSReadLine\ConsoleHost_history.txt"

if (Test-Path $psHist) {
    Copy-Item $psHist (Join-Path $outputDir "historico_powershell.txt")
}

Get-History |
    Export-Csv (Join-Path $outputDir "ps_session_history.csv") -NoTypeInformation

# ------------------------------------------
# 10. Artefatos de Navegador
# ------------------------------------------
$browserDir = Join-Path $outputDir "Browser"
New-Item -ItemType Directory -Path $browserDir -Force | Out-Null

$chromiumPaths = @(
    "$env:LOCALAPPDATA\Google\Chrome\User Data\Default",
    "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default"
)

foreach ($path in $chromiumPaths) {
    if (Test-Path $path) {
        $name = Split-Path (Split-Path $path -Parent) -Leaf
        $dest = Join-Path $browserDir $name

        New-Item -ItemType Directory -Path $dest -Force | Out-Null

        foreach ($f in @("History","Cookies","Login Data","Web Data","Bookmarks")) {
            $src = Join-Path $path $f
            if (Test-Path $src) {
                Copy-Item $src (Join-Path $dest $f) -Force
            }
        }
    }
}

# Firefox
$ffProfiles = Join-Path $env:APPDATA "Mozilla\Firefox\Profiles"

if (Test-Path $ffProfiles) {
    Get-ChildItem $ffProfiles -Directory | ForEach-Object {
        $dest = Join-Path $browserDir ("Firefox_" + $_.Name)
        New-Item -ItemType Directory -Path $dest -Force | Out-Null

        foreach ($f in @("places.sqlite","cookies.sqlite","key4.db","logins.json")) {
            $src = Join-Path $_.FullName $f
            if (Test-Path $src) {
                Copy-Item $src (Join-Path $dest $f) -Force
            }
        }
    }
}

# ------------------------------------------
# 11. Hives do Registro
# ------------------------------------------
$hiveDir = Join-Path $outputDir "Hives_Registro"
New-Item -ItemType Directory -Path $hiveDir -Force | Out-Null

reg save HKLM\SAM (Join-Path $hiveDir "SAM.hive") /y
reg save HKLM\SYSTEM (Join-Path $hiveDir "SYSTEM.hive") /y
reg save HKLM\SECURITY (Join-Path $hiveDir "SECURITY.hive") /y

# ------------------------------------------
# 12. Dump LSASS
# ------------------------------------------
$lsass = Get-Process lsass -ErrorAction SilentlyContinue

if ($lsass) {
    rundll32.exe C:\Windows\System32\comsvcs.dll, MiniDump $lsass.Id (Join-Path $outputDir "lsass.dmp") full
}

# ------------------------------------------
# 13. Logs de Eventos
# ------------------------------------------
wevtutil epl System (Join-Path $outputDir "Sistema.evtx")
wevtutil epl Security (Join-Path $outputDir "Seguranca.evtx")
wevtutil epl Application (Join-Path $outputDir "Aplicacoes.evtx")

# ------------------------------------------
# 14. Serviços Persistentes
# ------------------------------------------
Get-CimInstance Win32_Service |
    Select-Object Name,DisplayName,State,StartMode,PathName |
    Export-Csv (Join-Path $outputDir "servicos_persistentes.csv") -NoTypeInformation

# ------------------------------------------
# 15. Linha do Tempo
# ------------------------------------------
Write-Host "[+] Criando linha do tempo..."

Get-ChildItem C:\ -Recurse -ErrorAction SilentlyContinue |
    Select-Object FullName,CreationTime,LastWriteTime,LastAccessTime,Length |
    Export-Csv (Join-Path $outputDir "linha_do_tempo.csv") -NoTypeInformation

# ------------------------------------------
# 16. Arquivos Recentes
# ------------------------------------------
Copy-Item "$env:APPDATA\Microsoft\Windows\Recent\*" (Join-Path $outputDir "Recentes") -Recurse -Force -ErrorAction SilentlyContinue

# ------------------------------------------
# 17. Hashes
# ------------------------------------------
Get-ChildItem -Recurse $outputDir |
    Get-FileHash -Algorithm SHA256 |
    Export-Csv (Join-Path $outputDir "hashes.csv") -NoTypeInformation

Write-Host "[+] TRIAGEM COMPLETA"
Start-Sleep 5
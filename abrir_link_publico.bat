@echo off
chcp 65001 >nul
cd /d "%~dp0"

echo ========================================================================
echo  CampusCred - Abrindo Link Publico HTTPS Temporario (Cloudflare Tunnel)
echo ========================================================================
echo.

set "CF_EXE=cloudflared"
where cloudflared >nul 2>&1
if errorlevel 1 (
    if exist "C:\Program Files (x86)\cloudflared\cloudflared.exe" (
        set "CF_EXE=C:\Program Files (x86)\cloudflared\cloudflared.exe"
    ) else if exist "C:\Program Files\cloudflared\cloudflared.exe" (
        set "CF_EXE=C:\Program Files\cloudflared\cloudflared.exe"
    ) else (
        echo [ERRO] cloudflared nao encontrado.
        echo Instale com: winget install --id Cloudflare.cloudflared --exact
        pause
        exit /b 1
    )
)

echo [1/2] Verificando se o site CampusCred esta ligado em http://127.0.0.1:8000 ...
powershell -NoProfile -Command "try { $r = Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:8000/api/health' -TimeoutSec 3; if ($r.StatusCode -eq 200) { exit 0 } else { exit 1 } } catch { exit 1 }"
if errorlevel 1 (
    echo.
    echo [AVISO] O servidor local ainda nao esta rodando em http://127.0.0.1:8000!
    echo         Primeiro de duplo clique em "iniciar_site.bat", aguarde abrir o site,
    echo         e depois execute este arquivo novamente.
    echo.
    pause
    exit /b 1
)

echo [OK] Servidor local ativo!
echo.
echo [2/2] Gerando link HTTPS publico temporario...
echo       Copie o endereco "https://...trycloudflare.com" exibido abaixo.
echo       (Mantenha esta janela aberta. Aperte Ctrl+C para encerrar o link.)
echo.
"%CF_EXE%" tunnel --url http://127.0.0.1:8000
pause

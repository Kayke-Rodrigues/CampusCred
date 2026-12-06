@echo off
chcp 65001 >nul
cd /d "%~dp0"

echo ========================================================================
echo  CampusCred - Iniciando Servidor Web (FastAPI + Oracle python-oracledb)
echo ========================================================================

if not exist ".venv\Scripts\python.exe" (
    echo [ERRO] Ambiente virtual .venv nao encontrado.
    echo Execute: python -m venv .venv ^&^& .\.venv\Scripts\pip.exe install -r requirements.txt
    pause
    exit /b 1
)

if not exist ".env" (
    echo [ERRO] Arquivo .env nao encontrado. Copie .env.example para .env e defina sua senha.
    pause
    exit /b 1
)

echo.
echo [1/2] Testando conexao com o Oracle...
.\.venv\Scripts\python.exe app\test_connection.py
if errorlevel 1 (
    echo.
    echo [DICA] Se o Listener do Oracle XE estiver parado, execute em PowerShell Admin:
    echo        Start-Service OracleOraDB21Home1TNSListener
    pause
    exit /b 1
)

echo.
echo [2/2] Abrindo http://127.0.0.1:8000 e iniciando o servidor...
echo       (Mantenha esta janela aberta. Pressione Ctrl+C para encerrar.)
echo.
start "" cmd /c "timeout /t 2 /nobreak >nul & start http://127.0.0.1:8000"
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --reload
pause

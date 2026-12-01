@echo off
title Iniciar PI40
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\iniciar-pi40.ps1"
if errorlevel 1 goto failed
exit /b 0

:failed
echo.
echo A inicializacao nao foi concluida. Verifique a mensagem acima e o status do sistema.
pause
exit /b 1

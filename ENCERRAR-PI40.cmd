@echo off
title Encerrar PI40 com seguranca
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\encerrar-pi40.ps1"
if errorlevel 1 goto failed
exit /b 0

:failed
echo.
echo O encerramento nao foi concluido. A janela do dashboard foi mantida aberta.
pause
exit /b 1

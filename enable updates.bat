@echo off
:: 原作者: tsgrgo (https://github.com/tsgrgo/windows-update-disabler)
:: Windows Update を有効に戻す。「disable updates.bat」の変更をすべて元に戻す
:: PsExec は使わず、一度だけのタスクスケジューラで SYSTEM 権限を取る
:: ログは このフォルダーの logs\ に残る

:: 管理者権限と SYSTEM 権限を取る
if not "%~1"=="admin" (powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0' -ArgumentList 'admin'" & exit /b)
if not "%~2"=="system" goto :launch_as_system
goto :main

:launch_as_system
setlocal
for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"') do set "TS=%%t"
if not exist "%~dp0logs" mkdir "%~dp0logs"
set "LOG=%~dp0logs\%~n0_%TS%.log"
set "RUNNER=%TEMP%\wud_%TS%.cmd"
set "TASK=WUDisabler_%TS%"
> "%RUNNER%" echo @call "%~f0" admin system ^> "%LOG%" 2^>^&1
>>"%RUNNER%" echo @echo __WUD_DONE__^>^> "%LOG%"
>>"%RUNNER%" echo @(goto) 2^>nul ^& del "%%~f0"

echo SYSTEM 権限で実行しています。終わるまでこの画面を閉じないでください。
echo ログ: %LOG%
echo.
schtasks /Create /tn "%TASK%" /tr "'%RUNNER%'" /sc ONCE /st 00:00 /rl HIGHEST /ru SYSTEM /f >nul 2>&1
schtasks /Run /tn "%TASK%" >nul || (echo [エラー] SYSTEM 権限のタスクを起動できませんでした & pause & exit /b 1)
schtasks /Delete /tn "%TASK%" /f >nul

powershell -NoProfile -Command "$p='%LOG%'; $n=0; while (-not (Test-Path -LiteralPath $p)) { Start-Sleep -Milliseconds 200; if (++$n -gt 150) { Write-Host '[エラー] 30 秒待ってもログができませんでした'; exit 1 } }; Get-Content -LiteralPath $p -Wait -Encoding Oem | ForEach-Object { if ($_ -eq '__WUD_DONE__') { exit 0 }; $_ }"
echo.
pause
exit /b

:main
echo ==== %~nx0 / %COMPUTERNAME% / %DATE% %TIME% ====

echo.
echo ---- 更新に関わるサービスを有効に戻します
sc config wuauserv start= auto
sc config UsoSvc start= auto
sc query uhssvc >nul 2>&1 && sc config uhssvc start= delayed-auto
sc config InstallService start= demand

echo.
echo ---- 退避した DLL を元の名前に戻します
for %%i in (WaaSMedicSvc, wuaueng) do call :restore_dll %%i

echo.
echo ---- レジストリを元に戻します
reg add "HKLM\SYSTEM\CurrentControlSet\Services\WaaSMedicSvc" /v Start /t REG_DWORD /d 3 /f
reg add "HKLM\SYSTEM\CurrentControlSet\Services\WaaSMedicSvc" /v FailureActions /t REG_BINARY /d 840300000000000000000000030000001400000001000000c0d4010001000000e09304000000000000000000 /f
reg delete "HKLM\Software\Policies\Microsoft\Windows\WindowsUpdate\AU" /v "NoAutoUpdate" /f

echo.
echo ---- 更新に関わるタスクを有効に戻します
powershell -NoProfile -Command $paths = @( ^
'\Microsoft\Windows\InstallService*', ^
'\Microsoft\Windows\UpdateOrchestrator*', ^
'\Microsoft\Windows\UpdateAssistant*', ^
'\Microsoft\Windows\WaaSMedic*', ^
'\Microsoft\Windows\WindowsUpdate*', ^
'\Microsoft\WindowsUpdate*' ^
); ^
foreach ($path in $paths) { Get-ScheduledTask -TaskPath $path ^| Enable-ScheduledTask -ErrorAction SilentlyContinue ^| ForEach-Object { '  有効: ' + $_.TaskPath + $_.TaskName } }

echo.
echo 完了しました
exit /b 0

:: System32\<名前>_BAK.dll を <名前>.dll に戻し、所有者を TrustedInstaller に戻す
:restore_dll
set "DLL=C:\Windows\System32\%1.dll"
set "BAK=C:\Windows\System32\%1_BAK.dll"
if not exist "%BAK%" (echo   %1_BAK.dll はありません。%1.dll はそのままです & exit /b 0)
if exist "%DLL%" (echo   %1.dll はすでにあります。%1_BAK.dll は残します & exit /b 0)
takeown /f "%BAK%" >nul && icacls "%BAK%" /grant *S-1-1-0:F >nul
rename "%BAK%" %1.dll || (echo   [警告] %1_BAK.dll の名前を戻せませんでした & exit /b 1)
icacls "%DLL%" /setowner "NT SERVICE\TrustedInstaller" >nul && icacls "%DLL%" /remove *S-1-1-0 >nul
echo   %1_BAK.dll を %1.dll に戻しました
exit /b 0

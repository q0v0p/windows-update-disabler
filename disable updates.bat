@echo off
:: 原作者: tsgrgo (https://github.com/tsgrgo/windows-update-disabler)
:: Windows Update を完全に止める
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
echo 「設定」アプリが開いていたら、先に閉じます。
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
echo ---- 「設定」アプリと更新の通知を閉じます
:: 「設定」の Windows Update の画面を開いたままサービスを止めると、画面がつながりなおそうとし続け、
:: C:\ProgramData\USOShared\Logs\User に UpdateUx.*.etl を何十 GB も書き続けることがある
for %%p in (SystemSettings.exe, MoNotificationUx.exe) do call :close_process %%p

echo.
echo ---- 更新に関わるサービスを無効化します
:: InstallService（Microsoft Store インストール サービス）は、アプリの更新を探すたびに
:: wuauserv を「無効」から「手動」に戻して起動しようとするので、先に止める
for %%i in (InstallService, wuauserv, UsoSvc, uhssvc, WaaSMedicSvc) do call :disable_service %%i

echo.
echo ---- サービスの DLL を名前を変えて退避します
for %%i in (WaaSMedicSvc, wuaueng) do call :rename_dll %%i

echo.
echo ---- レジストリを書き換えます
reg add "HKLM\SYSTEM\CurrentControlSet\Services\WaaSMedicSvc" /v Start /t REG_DWORD /d 4 /f
reg add "HKLM\SYSTEM\CurrentControlSet\Services\WaaSMedicSvc" /v FailureActions /t REG_BINARY /d 000000000000000000000000030000001400000000000000c0d4010000000000e09304000000000000000000 /f
reg add "HKLM\Software\Policies\Microsoft\Windows\WindowsUpdate\AU" /v NoAutoUpdate /t REG_DWORD /d 1 /f

echo.
echo ---- ダウンロード済みの更新ファイルを消します
if exist C:\Windows\SoftwareDistribution (
	erase /f /s /q C:\Windows\SoftwareDistribution\*.* >nul
	rmdir /s /q C:\Windows\SoftwareDistribution
)

echo.
echo ---- 更新に関わるタスクを無効化します
powershell -NoProfile -Command $paths = @( ^
'\Microsoft\Windows\InstallService*', ^
'\Microsoft\Windows\UpdateOrchestrator*', ^
'\Microsoft\Windows\UpdateAssistant*', ^
'\Microsoft\Windows\WaaSMedic*', ^
'\Microsoft\Windows\WindowsUpdate*', ^
'\Microsoft\WindowsUpdate*' ^
); ^
foreach ($path in $paths) { Get-ScheduledTask -TaskPath $path ^| Disable-ScheduledTask -ErrorAction SilentlyContinue ^| ForEach-Object { '  無効: ' + $_.TaskPath + $_.TaskName } }

echo.
echo 完了しました
exit /b 0

:: 動いていればプロセスを終わらせる
:close_process
tasklist /fi "imagename eq %1" 2>nul | "%SystemRoot%\System32\find.exe" /i "%1" >nul || (echo   %1 は動いていません & exit /b 0)
taskkill /f /im %1 >nul 2>&1 && (echo   %1 を閉じました & exit /b 0)
echo   [警告] %1 を閉じられませんでした
exit /b 1

:: サービスを無効にして止める。止まるまで最大 15 回（約 30 秒）待つ
:disable_service
sc query %1 >nul 2>&1 || (echo   %1 はこの PC にありません。飛ばします & exit /b 0)
echo   %1
sc config %1 start= disabled >nul
sc failure %1 reset= 0 actions= "" >nul
net stop %1 /y >nul 2>&1
set /a RETRY=0
:disable_service_wait
sc query %1 | findstr /c:"RUNNING" /c:"STOP_PENDING" >nul || (echo     停止・無効化しました & exit /b 0)
set /a RETRY+=1
if %RETRY% geq 15 (echo     [警告] %1 が止まりませんでした & exit /b 1)
ping -n 3 127.0.0.1 >nul
net stop %1 /y >nul 2>&1
goto :disable_service_wait

:: System32\<名前>.dll を <名前>_BAK.dll に変え、所有者を TrustedInstaller に戻す
:rename_dll
set "DLL=C:\Windows\System32\%1.dll"
set "BAK=C:\Windows\System32\%1_BAK.dll"
if exist "%BAK%" if not exist "%DLL%" (echo   %1.dll は退避済みです & exit /b 0)
if not exist "%DLL%" (echo   [警告] %1.dll が見つかりません & exit /b 1)
takeown /f "%DLL%" >nul && icacls "%DLL%" /grant *S-1-1-0:F >nul
:: 更新で DLL が戻され、古い _BAK も残っているときは古いほうを消す
if exist "%BAK%" (takeown /f "%BAK%" >nul & icacls "%BAK%" /grant *S-1-1-0:F >nul & del /f /q "%BAK%")
rename "%DLL%" %1_BAK.dll || (echo   [警告] %1.dll の名前を変えられませんでした & exit /b 1)
icacls "%BAK%" /setowner "NT SERVICE\TrustedInstaller" >nul && icacls "%BAK%" /remove *S-1-1-0 >nul
echo   %1.dll を %1_BAK.dll に変えました
exit /b 0

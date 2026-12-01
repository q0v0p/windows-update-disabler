# Windows Update Disabler（q0v0p 版）

Windows の自動更新を止めるバッチです。止めたあとに裏で動き続けるものは残しません。

[tsgrgo/windows-update-disabler](https://github.com/tsgrgo/windows-update-disabler) のフォークです。元との違いは「[元との違い](#元との違い)」に書いています。

> [!WARNING]
> 実行する前に、Windows の更新がすべて終わっていて、更新のダウンロードやインストールが進んでいないことを確かめてください。更新の途中で止めると Windows が壊れることがあります。
> 「再起動して更新を完了」が出ているときは、先に再起動してください。

## 使い方

1. **取得する**

    ```powershell
    git clone https://github.com/q0v0p/windows-update-disabler.git
    ```

    ZIP で取得するときは「[文字コードについて](#文字コードについて)」を読んでください。

2. **更新が進んでいないか確かめる**

    **設定 > Windows Update** を開き、ダウンロード中・インストール中・再起動待ちの更新がないことを確かめます。
    確かめたら **「設定」を閉じてください**（理由は「[「設定」の Windows Update の画面について](#設定の-windows-update-の画面について)」）。

3. **実行する**

    `disable updates.bat` をダブルクリックします。「設定」アプリと更新の通知が開いていたら、バッチが先に閉じます。管理者の確認（UAC）が出たら「はい」を押します。
    画面に進み具合が出て、最後に「完了しました」と出たら終わりです。何かキーを押すと画面が閉じます。

4. **元に戻す（必要なとき）**

    `enable updates.bat` を実行すると、`disable updates.bat` の変更をすべて元に戻します。

## 「設定」の Windows Update の画面について

> [!CAUTION]
> Windows Update を止めている間は、**設定 > Windows Update** の画面を開いたままにしないでください。

この画面は、裏で更新のサービスとやり取りしています。画面を開いたままサービスを止めると、画面がつながりなおそうとし続け、`C:\ProgramData\USOShared\Logs\User` に `UpdateUx.*.etl` を書き続けます。
実際に、画面を開いたまま止めたとき、5 時間半で数十 GB（数十万ファイル）のログができ、「設定」が CPU を平均 1.6 コア分使い続けました。

- `disable updates.bat` は、サービスを止める前に「設定」（`SystemSettings.exe`）と更新の通知（`MoNotificationUx.exe`）を閉じます。
- 止めたあとに開いて同じことが起きたら、「設定」を閉じてください。ログが増えているかは、`C:\ProgramData\USOShared\Logs\User` の大きさで分かります。

## 手動で更新するとき

セキュリティのため、ときどき手動で更新してください。

1. `enable updates.bat` を実行して Windows Update を有効に戻します。
2. **設定 > Windows Update** で更新をインストールし、必要なら再起動します。
3. `disable updates.bat` をもう一度実行して止めます。

## Windows Update サービスだけを一時的に使うとき

Microsoft Store など、Windows Update サービスを使うアプリがあります。

`disable updates.bat` は Microsoft Store インストール サービスも止めるので、止めている間は Store アプリ（ChatGPT など）のインストールや更新ができません。

1. `use update service.bat` を実行すると、Windows Update サービスと Microsoft Store インストール サービスが使えるようになります。
2. そのアプリを使います。
3. 使い終わったら `disable updates.bat` をもう一度実行します。

## ログ

実行するたびに、このフォルダーの `logs\` に `<バッチ名>_<日時>.log` が残ります（例: `logs\disable updates_20261201_093000.log`）。
画面に出た内容と同じものです。うまくいかなかったときはここを見てください。`logs\` は Git に入りません。

## 何をするか

`disable updates.bat` は次のことをします。

- **Microsoft Store インストール サービス（InstallService）**、**Windows Update サービス（wuauserv）**、**Update Orchestrator サービス（UsoSvc）**、**Microsoft Update Health Service（uhssvc）**、**Windows Update Medic サービス（WaaSMedicSvc）** を無効にして止めます。
- `WaaSMedicSvc.dll` と `wuaueng.dll` の名前を `*_BAK.dll` に変え、Windows が勝手にサービスを直さないようにします。
- 自動更新を止めるようにレジストリを書き換えます。
- ダウンロード済みの更新ファイル（`C:\Windows\SoftwareDistribution`）を消します。
- 更新に関わるタスクスケジューラのタスクをすべて無効にします。

## SYSTEM 権限を取るしくみ

いくつかのサービスとタスクは管理者でも変えられず、SYSTEM 権限が要ります。
このフォークでは PsExec を使わず、次の手順で SYSTEM 権限を取ります（元の `Remove-PsExec` ブランチと同じ考え方です）。

1. 管理者として自分自身を起動しなおします（UAC が出ます）。
2. SYSTEM で動くタスクを一度だけ作って実行し、すぐに消します。タスク名は `WUDisabler_<日時>` です。
3. そのタスクがバッチの本体を実行し、出力を `logs\` のログに書きます。最初の画面はそのログを表示し、終わると止まります。

## 元との違い

- **PsExec を使わない。** `PsExec.exe` を削除し、一度だけのタスクスケジューラで SYSTEM 権限を取ります。
- **日本語にした。** README、画面の表示、コメントを日本語にしました。
- **ログを残す。** 実行ごとに `logs\` にログを残し、終わると画面に「完了しました」と出て止まります。
- **サービス停止の再試行を直した。** 元はサービスが止まらないときの再試行が `for` の中の `goto` で、2 回目以降のサービス名が正しく渡りませんでした。サブルーチンにして、最大 15 回（約 30 秒）待つようにしました。
- **Microsoft Store インストール サービスも止める。** このサービスは Store アプリの更新を探すたびに（30 分ごと）、SYSTEM 権限で wuauserv を「無効」から「手動」に戻して起動します。`wuaueng.dll` は退避済みなので起動に失敗し、「Windows Update サービスは、次のエラーで終了しました: 指定されたモジュールが見つかりません。」（Service Control Manager 7023）が 1 日に約 50 回、システムのログに残っていました。`enable updates.bat` と `use update service.bat` では「手動」に戻します。
- **先に「設定」を閉じる。** 「設定」の Windows Update の画面を開いたまま止めると、ログを何十 GB も書き続けることがあるためです（「[「設定」の Windows Update の画面について](#設定の-windows-update-の画面について)」）。
- **くり返し実行しても困らないようにした。** DLL がすでに退避済み・復元済みのときや、この PC にないサービスは飛ばします。

## 文字コードについて

バッチは日本語を含むので、作業フォルダーでは **Shift_JIS（CP932）・CRLF** で置かれます。`cmd.exe` は日本語版 Windows でこの文字コードのバッチを正しく読みます。
GitHub 上では UTF-8 で保存しており、`git clone` すると `.gitattributes` の `working-tree-encoding=CP932` で自動的に Shift_JIS に変わります。

ZIP で取得したり、GitHub の画面からコピーしたりすると UTF-8 のままになり、日本語が化けて正しく動きません。`git clone` を使ってください。

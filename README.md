# IsoNote

入れ子フォルダ＋書類型のノートアプリ（隔離カメラ内蔵）。iOS 16 以上。

## ビルド手順（Windows から）

1. このフォルダを GitHub リポジトリとして push する（`main` または `master` ブランチ）。
2. GitHub の **Actions** タブで「Build unsigned IPA」が自動実行される（手動実行も可）。
3. 完了後、実行結果ページの **Artifacts** から `IsoNote-unsigned-ipa` をダウンロードして展開し、`IsoNote.ipa` を取り出す。
4. Sideloadly で `IsoNote.ipa` を iPhone にインストールする（署名は Sideloadly が行う）。

バンドルIDは `project.yml` の `PRODUCT_BUNDLE_IDENTIFIER`（既定 `com.example.isonote`）で変更できます。

## 保存場所

- `Documents/notes_data.json` … フォルダ・書類・ブロックのメタデータ
- `Documents/IsolatedImages/` … 撮影画像（JPEG、写真アプリには保存しない）
- `Documents/Thumbnails/` … 表示用サムネイル

すべて iCloud バックアップ対象外（`isExcludedFromBackup = true`）です。

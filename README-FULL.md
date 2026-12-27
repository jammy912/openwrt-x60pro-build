# 完整版 image（`-full`）

[原版](README.md)加上常用套件的 image。套件直接內建在 squashfs，所以用「保留設定」升級時，**套件和設定都會留著**，不用重裝。

> ⚠️ 適用機器和原版相同：只能刷在已刷入 Yuzhii U-Boot、而且 layout 是 `ubi-107m` 的 RG-X60 Pro。原廠 U-Boot 刷了會開不了機。

## 該用哪一包

| | 原版 | 完整版 |
|---|---|---|
| Release tag | `v<版本>-107m` | `v<版本>-107m-full` |
| 套件 | 和官方 release 相同 | 再加上 [`config/packages-full.txt`](config/packages-full.txt) |
| kernel、分割、機型 | 107M | 和原版完全相同 |
| 做法 | 從官方原始碼編譯，約 3 小時 | 用官方 ImageBuilder 組合，約 3 分鐘 |
| 適合 | 想自己用 `apk` 裝套件 | 想一次升級完成 |

從 25.12.6 升到 25.12.7 完整版已在實機驗證：保留設定刷入，一次完成。

## 升級步驟

1. 在 LuCI「系統 → 備份／更新韌體」下載備份到電腦。
2. 從 [Releases](../../releases) 下載 `*-107m-full-squashfs-sysupgrade.bin`。**檔名要有 `full`**，刷成原版的話，加裝的套件會消失。
3. 在同一頁上傳，確認畫面上的 SHA256 和 Release 的 `sha256sums` 相同。
4. 只勾「保留當前設定」，按「繼續」，等 3 到 5 分鐘，中途不要斷電。

也可以用 SSH（`-T` 只測試，不會刷）：

```sh
cd /tmp
sha256sum -c sha256sums && sysupgrade -T *-full-squashfs-sysupgrade.bin
sysupgrade *-full-squashfs-sysupgrade.bin
```

出現 image 不相容的警告時不要刷，也不要用 `-F` 強制。

### 升級前要注意

- **自己加裝的套件**要先寫進 `config/packages-full.txt` 再 build，不然會消失。
- **自己寫的服務**：`sysupgrade` 不保留 `/etc/rc.d/`，只保留 `/etc/init.d/` 的腳本，升級後服務會變成沒啟用。把啟用連結也加進 `/etc/sysupgrade.conf`，例如 `/etc/rc.d/S99myservice`。套件附的服務不受影響。
- **其他自訂檔案**：用 `sysupgrade -l` 確認在保留清單裡。
- **大版本更新的套件**可能會轉換設定檔格式，要退回舊版時，得用升級前的備份。

## 自動 build

不用手動操作，官方出新版後兩包會先後自動發佈：

1. `build.yml` 每天 UTC 01:23（台灣 09:23）檢查官方最新穩定版。有新版、而且本 repo 還沒有對應的 Release，就編譯原版。
2. `build.yml` 每次成功結束後（包括當天沒有新版），會觸發 `build-full.yml`。
3. `build-full.yml` 找出版本最高的原版 Release，還沒有對應的 `-full` 就組一份，已經有就跳過。

原版失敗時，完整版當天不會跑；兩邊都會在隔天的檢查再試一次。public repo 超過 60 天沒有活動，GitHub 會停用排程，要到 Actions 頁面重新啟用。

### 手動 build

Actions →「Build full image (107M + packages)」→ Run workflow：

- `base_tag` 留空：用版本最高的原版 Release。
- 填 `v25.12.7-107m`：指定以哪個原版為底。

手動執行會覆蓋同版本的 `-full` Release。改過程式或清單後要開新的 run，不要按 Re-run jobs，那會用舊的 commit。

## 增減套件

編輯 `config/packages-full.txt`，push 後手動 build：

- 一行一個套件名稱，前面加 `-` 表示排除，`#` 開頭是註解。
- 只要列出主要套件，依賴會自動帶入。不要寫帶 ABI 版號的名稱，例如 `libubox20260213`。
- 排除套件後，如果檢查出現「完整版少了原版有的套件」，先用 `apk info -r <套件>` 確認它只有被排除的套件在用，再把它也加進排除清單。

已排除 `owut` 和 Attended Sysupgrade：官方升級服務沒有 107M 這個機型。

## 運作方式

原理和官方的 Attended Sysupgrade 相同，都是用 ImageBuilder 把官方編好的套件組成 image。差別是多加了 107M 機型，kernel 則直接取自原版 Release，不重新編譯。

| 檔案 | 用途 |
|---|---|
| `.github/workflows/build-full.yml` | 選定原版 → 下載官方 ImageBuilder → 組 image → 驗證 → 發佈 |
| `config/packages-full.txt` | 套件清單 |
| `scripts/prepare-ib.sh` | 在 ImageBuilder 加入 107M 機型（沿用 `patch-107m.sh`），放入原版 kernel |
| `scripts/verify-full.sh` | 和原版比對 |

發佈前會檢查以下項目，任何一項不符就不發佈：

- 分割是 107M，機型只接受 `ruijie,rg-x60-pro-107m`。
- kernel 和原版逐 byte 相同，kernel 套件的 vermagic 也一致。
- 清單上的套件都有裝，排除的都不在。
- 除了明確排除的，原版有的套件一個都不能少。
- 網路埠和 MAC 位址的設定腳本和原版相同。

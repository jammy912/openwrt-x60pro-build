# OpenWrt for Ruijie RG-X60 Pro — 107M UBI layout

用 GitHub Actions 從**官方 OpenWrt 原始碼**編譯 Ruijie RG-X60 Pro 的 image，並把 UBI 分割從 63 MiB 擴大成 107 MiB。
編出來的 kernel vermagic 和官方 release 一致，所以刷好之後仍然可以直接 `apk add` 官方 feed 的 kmod。

> ⚠️ 這個 image **只能**用在已經刷入 Yuzhii U-Boot（[bl-mt798x-dhcpd](https://github.com/Yuzhii0718/bl-mt798x-dhcpd)）、而且 layout 選 `ubi-107m` 的機器上。
> 原廠 Ruijie U-Boot 把 ubi 寫死成 `64512k`，直接刷這個 image 會開不了機。
>
> 本 repo 的 build 不會下載或編譯 U-Boot，只是分割表必須和它一致。U-Boot 原始碼另有備份 fork：[jammy912/bl-mt798x-dhcpd](https://github.com/jammy912/bl-mt798x-dhcpd)。

## 兩種 image

| Release tag | 內容 |
|---|---|
| `v<版本>-107m` | 原版：套件組合和官方 release 相同 |
| `v<版本>-107m-full` | 完整版：同一個 kernel，另外內建 tailscale、AdGuardHome 等套件，保留設定升級時套件不會消失。說明見 [README-FULL.md](README-FULL.md) |

官方出新的穩定版時，兩種都會自動 build 並發佈到 [Releases](../../releases)。

## 分割表

和 Yuzhii U-Boot 的 `ubi-107m` layout 完全一致：

```
nmbm0:1024k(bl2),512k(u-boot-env),2048k(Factory),2048k(fip),512k(product_info),512k(kdump),109568k(ubi)
```

| 分割 | 起點 | 大小 |
|---|---|---|
| ubi（官方） | `0x680000` | `0x3f00000`（63 MiB） |
| ubi（本 repo） | `0x680000` | `0x6b00000`（107 MiB，共 856 個 PEB） |

`product_info` 不能刪，官方的 `02_network` 和 `11_fix_wifi_mac` 都從這裡讀 MAC 位址。

## Repo 結構

| 檔案 | 用途 |
|---|---|
| `.github/workflows/build.yml` | 每天檢查官方新版；clone 官方 tag → 套用 patch → 產生 config → 編譯 → 驗證 image → 發佈 |
| `scripts/patch-107m.sh` | 新增 `ruijie_rg-x60-pro-107m` device：複製官方 DTS 後用 sed 改 reg、compatible、model；board 腳本加上新的 board name。改之前和改之後都會驗證，不符就失敗 |
| `scripts/make-config.sh` | 以官方同版本的 `config.buildinfo` 為 seed，加上 `config/packages.txt` 的套件，再跑 `make defconfig`，並驗證每個套件都有選到 |
| `scripts/verify-image.sh` | 從 sysupgrade.bin 拆出 FIT 內的 DTB，檢查 ubi 是 `0x680000 + 0x6b00000`，並檢查 metadata |
| `config/packages.txt` | 原版要內建進 squashfs 的套件；前面加 `-` 表示排除 |
| `build-full.yml`、`packages-full.txt`、`prepare-ib.sh`、`verify-full.sh` | 完整版專用，見 [README-FULL.md](README-FULL.md) |
| [`docs/workflow-explained.html`](docs/workflow-explained.html) | 圖解這些 workflow 的運作原理。GitHub 只會顯示原始碼，請下載後用瀏覽器開啟 |

## 使用方式

### 自動 build

`build.yml` 每天 UTC 01:23（台灣 09:23）讀取官方的 `downloads.openwrt.org/.versions.json`，以下條件都成立才會 build：

- 官方最新穩定版的 git tag 存在。
- 官方 filogic 的 `config.buildinfo`、`feeds.buildinfo` 和 kmods 都已經上架。
- 本 repo 還沒有 `v<版本>-107m` 這個 Release。

失敗時不會發佈，隔天會再試一次。跟的是官方最新穩定版，所以大版本（例如 26.x）也會自動嘗試。public repo 超過 60 天沒有活動，GitHub 會停用排程，要到 Actions 頁面重新啟用。

### 手動 build

1. 到 Actions 頁籤，選「Build OpenWrt for RG-X60 Pro (107M)」，按 Run workflow，輸入官方 tag（例如 `v25.12.7`）。tag 不存在時會直接報錯。一次大約 3 小時。
2. workflow 會依序檢查以下關卡，任何一項不符就直接失敗：
   - 上游 DTS 的 ubi reg、compatible、model，以及 7 個 partition 起點都和預期一致。
   - `packages.txt` 的每個套件在 `make defconfig` 之後都還是 `=y`。
   - 編完 kernel 後，`.vermagic` 等於官方 kmods 目錄的 hash。
   - 產出的 image 中，DTB 的 ubi 分割是 107M，board 是 `ruijie,rg-x60-pro-107m`。
3. 全部關卡通過後，會自動發佈到 **Releases**（tag `<openwrt tag>-107m`，例如 `v25.12.6-107m`），附 `*-squashfs-sysupgrade.bin`、`*-initramfs-kernel.bin`、`sha256sums`、`vermagic.txt`、`verify-report.txt`。同版本重跑會覆蓋舊的 release；勾選略過 vermagic 檢查時不發佈。
4. 不論成功或失敗，完整產出（含 `defconfig.diff`、build log）都會上傳成 Actions artifact，保留 30 天。

在本機驗證 image（Linux 或 WSL）：

```bash
sudo apt-get install -y u-boot-tools device-tree-compiler
bash scripts/verify-image.sh <...-ruijie_rg-x60-pro-107m-squashfs-sysupgrade.bin>
```

## 設計重點

- **vermagic 和官方一致**：vermagic 是 kernel `.config` 中所有 `=y`/`=m` 的 md5，會受到被選取 kmod 的 KCONFIG 影響（見 `include/kernel-defaults.mk`）。所以保留官方的 `CONFIG_ALL_KMODS` 和 `CONFIG_COLLECT_KERNEL_DEBUG`，只拿掉 device 選擇、SDK、ImageBuilder 等產出物設定。
- **原版的套件組合與官方 release 相同**（`config/packages.txt` 為空），其餘套件刷機後再用 apk 安裝，或直接用完整版。
- **新的 board name `ruijie,rg-x60-pro-107m`**：官方 63MB 版的 image 會被 sysupgrade 的 metadata 檢查拒絕。原版 image 內仍有官方的 `owut` / `attendedsysupgrade`（完整版已移除），**不要用它們升級**。升級伺服器沒有這個 profile，理論上會直接失敗，但不要依賴這一點；一律用本 repo 編出的 sysupgrade.bin 升級。
- **跨版本編譯**：每日檢查會自動處理，也可以手動輸入 tag。上游如果改了相關的 DTS、檔案或套件名稱，workflow 會直接失敗，提醒你人工確認，不會默默編出錯誤的 image。

## 已經在用 107M 的機器：升級

建議用完整版，保留設定刷入即可，步驟見 [README-FULL.md](README-FULL.md#升級步驟)。用原版升級的話設定會保留，但加裝的套件會消失，要重新安裝。

## 第一次刷機流程概要

1. 備份所有 mtd 分割，特別是 `Factory` 和 `product_info`，這兩個無法重建。
2. 刷入 Yuzhii FIP，**layout 保持 default**，先確認現有系統照常開機。
3. 進入 failsafe 的 Web Console，執行 `mtd list` 和 `nmbm nmbm0 info`，確認 NAND 容量足夠（nmbm0 ≥ `0x7180000`）。
4. 把 layout 切成 `ubi-107m`，執行 `mtd erase ubi`，再上傳本 repo 的 sysupgrade.bin。
5. 開機後確認：`/proc/mtd` 的 ubi 是 `06b00000`，`/sys/class/ubi/ubi0/total_eraseblocks` 是 856。
6. **先裝回套件，再還原設定，順序不能反。**（第 4 步刷完整版的話，清單內的套件已經內建，不用再裝。）
   - `sysupgrade -b` 的備份只包含設定（`/etc/config`、各服務的狀態檔等），**不包含套件清單和程式本體**。
   - 刷機前另外保存 `/etc/apk/world`。刷完確認 WAN 能連外網後，先 `apk add` 裝回套件，再執行 `sysupgrade -r` 還原設定並重開機。
   - 順序反過來，就會出現「設定在、程式不在」的狀況，例如 tailscale 的設定還原了，tailscaled 卻沒有裝。
   - 從 failsafe 重刷一定不會保留設定。刷完到套件裝回之前，沒有 VPN 之類的遠端存取，請在機器旁用網路線操作。

刷 FIP 有變磚風險，救援需要 USB-TTL。使用風險自負。

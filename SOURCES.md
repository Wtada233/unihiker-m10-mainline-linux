# 源与固定校验值

| 组件 | 来源 | 固定版本 | 校验 |
|---|---|---|---|
| Mainline Linux | https://github.com/torvalds/linux.git | tag v7.4 commit `87b69755cfd30f028f8f8822a7f1ea88036f7d88` | commit hash |
| 精简 defconfig | 以 UNIHIKER kernel commit `e7327b51...` 的 `unihikerM10_linux_defconfig` 为底，用 mainline 7.4 Kconfig 解析并经 `savedefconfig` 导出 | `configs/unihikerM10_mainline_defconfig` | 315 行，`CONFIG_ARCH_TEGRA` 等非 Rockchip 平台关闭 |
| Board DTB（原始） | UNIHIKER M10 V1.6 vendor DTB | md5 `81b48225efe078e60bfa5bc43bdf7c71` | `assets/rk3308bs-unihikerM10.dtb` |
| UNIHIKER 6.1 魔改参考 | https://github.com/UNIHIKER/kernel.git branch `unhikerM10-6.1.118-product` | commits `c0d24f8`、`90d77de`、`e7327b516424352cfea3feaf4ec5472b1c959cf3` | 用于移植 gpio-init/ns2009 等，详见 DEBUGGING.md |
| WiFi firmware | linux-firmware / host `/lib/firmware/rtw88/rtw8723d_fw.bin` | md5 `ea7a621393871e579bcca1b9539e9639` | `assets/firmware/rtw88/rtw8723d_fw.bin` |
| BT firmware | https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git plain `rtl_bt/rtl8723ds_fw.bin` | md5 `f637f9946ea3ade8acc1ced9c692a2e3` | `assets/firmware/rtl_bt/rtl8723ds_fw.bin` |
| BT config | 同上 `rtl_bt/rtl8723ds_config.bin` | md5 `b39f6aaf6e2a3796c2cd1f651a425c79` | `assets/firmware/rtl_bt/rtl8723ds_config.bin` |
| 驱动 glue overlay | 本仓库 | `overlays/rk3308-m10-mainline.dts` | 编译产物 sha256 见 `out/SHA256SUMS` |
| 打包脚本 | 本仓库 | `packaging/postinst`、`packaging/postrm` | 将 boot payload 复制到 vfat `/boot` |

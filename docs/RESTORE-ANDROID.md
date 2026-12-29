# Going back to Android

You need the partition backup from step 1 of [INSTALL.md](INSTALL.md) (boot, super, vbmeta, dtbo, recovery…).

## Option A: restore your own backup

1. Enter Download mode: power off, hold **Vol+ and Vol−**, plug in the cable, press **Vol+**.
2. Flash the original partitions back, for example:
   ```sh
   heimdall flash --BOOT boot.img --RECOVERY recovery.img --DTBO dtbo.img --VBMETA vbmeta.img --SUPER super.img
   ```
   The partition names come from the PIT: `heimdall print-pit`.
3. Boot into recovery (Vol+ + Power) → **Wipe data/factory reset**. This erases the Linux rootfs from userdata.

## Option B: stock firmware

Flash the official Samsung firmware A115FXXU4CWC1 (AP/BL/CP/CSC) with Odin or heimdall. Use the normal `CSC`
(not `HOME_CSC`) so userdata is wiped.

## Notes

- **efs / sec_efs** (IMEI) are never touched by Linux, but keep your backup anyway.
- The bootloader stays unlocked. To relock it, restore stock firmware first, then use the OEM lock option in
  Download mode. Relocking with a modified boot partition will leave the phone unbootable.
- Only BOOT and USERDATA are changed by this project. If you only want to try Android again for a while, you can
  flash just your `boot.img` backup and do a factory reset.

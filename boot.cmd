load mmc 0:1 ${fdt_addr_r} /boot/sun50i-h6-orangepi-3-lts.dtb \
  && fdt addr ${fdt_addr_r} \
  && fdt resize 65536

load mmc 0:1 ${kernel_addr_r} /boot/Image
load mmc 0:1 ${ramdisk_addr_r} /boot/uInitrd

setenv bootargs "root="/dev/mmcblk0p1" \
  rootfstype="ext4" \
  rootwait \
  rw \
  console=ttyS0,115200"

booti ${kernel_addr_r} ${ramdisk_addr_r} ${fdt_addr_r}

# mkimage -C none -A arm -T script -d boot.cmd boot.scr


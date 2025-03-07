# syntax=docker/dockerfile:1-labs

FROM alpine:3.20 AS bootstrap

WORKDIR /tmp

ADD --checksum=sha256:02c7697e9a5351683bc56405b8e076f2acf0efb4dd49ce1b5a0dcdd398d5ca39 \
  https://github.com/orangepi-xunlong/linux-orangepi/archive/refs/heads/orange-pi-5.10-media.zip \
  linux-orange-pi-5.10-media.zip

ADD --checksum=sha256:703b7e5546b9db19f75b205f5c8d40f22238fa281e05f087aacb0da36540a928 \
  https://github.com/orangepi-xunlong/u-boot-orangepi/archive/refs/heads/v2021.10-sunxi.zip \
  u-boot-v2021.10-sunxi.zip

ADD --checksum=sha256:9551a51cc14943f238af8b7d3a212a518e9289c0517c2fa8421ace17fe2320b4 \
  https://github.com/ARM-software/arm-trusted-firmware/archive/refs/tags/v2.2.zip \
  arm-trusted-firmware-2.2.zip

ADD --checksum=sha256:9b368ce57f3e0aff7a4bfecfc237879bfc698f7a58f73dc6676a20b6d3b4e76d \
  https://ftp.gnu.org/gnu/glibc/glibc-2.40.tar.bz2 \
  glibc-2.40.tar.bz2

ADD --checksum=sha256:3311dff32e746499f4df0d5df04d7eb396382d7e108bb9250e7b519b837043a4 \
  https://busybox.net/downloads/busybox-1.37.0.tar.bz2 \
  busybox-1.37.0.tar.bz2

ADD --checksum=sha256:8dfe681531f0bd04fb9c53cf3c0a3368c616aa85d48938eebe2b516376e06a66 \
  https://mirrors.dotsrc.org/armbian-dl/_toolchain/gcc-arm-9.2-2019.12-x86_64-aarch64-none-linux-gnu.tar.xz \
  gcc-arm-9.2-2019.12-x86_64-aarch64-none-linux-gnu.tar.xz

RUN unzip -qq linux-orange-pi-5.10-media.zip && rm linux-orange-pi-5.10-media.zip \
  && unzip -qq u-boot-v2021.10-sunxi.zip && rm u-boot-v2021.10-sunxi.zip \
  && unzip -qq arm-trusted-firmware-2.2.zip && rm arm-trusted-firmware-2.2.zip \
  && tar -xjf glibc-2.40.tar.bz2 && rm glibc-2.40.tar.bz2 \
  && tar -xjf busybox-1.37.0.tar.bz2 && rm busybox-1.37.0.tar.bz2 \
  && tar -xf gcc-arm-9.2-2019.12-x86_64-aarch64-none-linux-gnu.tar.xz \
    && rm gcc-arm-9.2-2019.12-x86_64-aarch64-none-linux-gnu.tar.xz

RUN sed -i 's/u-boot-\$(UBOOTVERSION)/\$(UBOOTVERSION)/g' \
  u-boot-orangepi-2021.10-sunxi/scripts/dtc/pylibfdt/Makefile

# ---

FROM alpine:3.20 AS builder

WORKDIR /software

ENV PATH="$PATH:/opt/gcc-arm-9.2-2019.12-x86_64-aarch64-none-linux-gnu/bin"
ENV TARGET_TRIPLET="aarch64-none-linux-gnu"

COPY --from=bootstrap /tmp/linux-orangepi-orange-pi-5.10-media kernel
COPY --from=bootstrap /tmp/u-boot-orangepi-2021.10-sunxi bootloader
COPY --from=bootstrap /tmp/arm-trusted-firmware-2.2 firmware
COPY --from=bootstrap /tmp/glibc-2.40 glibc
COPY --from=bootstrap /tmp/busybox-1.37.0 busybox
COPY --from=bootstrap /tmp/gcc-arm-9.2-2019.12-x86_64-aarch64-none-linux-gnu /opt/gcc-arm-9.2-2019.12-x86_64-aarch64-none-linux-gnu

RUN apk update --no-cache \
  && apk add --no-cache \
    build-base gcompat bison flex dtc python3 \
    python3-dev openssl-dev py3-elftools py3-setuptools swig \
    git linux-headers findutils perl tar xz \
    openssl u-boot-tools gawk grep rsync

# TODO(annad): Debug build
# RUN cd /software/firmware \
#   && make ENABLE_BACKTRACE=1 PLAT=sun50i_h6 DEBUG=0 bl31 -j32 CROSS_COMPILE=$TARGET_TRIPLET- \

RUN cd /software/firmware \
  && make -j`nproc` PLAT=sun50i_h6 CROSS_COMPILE=$TARGET_TRIPLET- bl31

RUN cd /software/bootloader \
  && make -j`nproc` orangepi_3_lts_defconfig CROSS_COMPILE=$TARGET_TRIPLET- \
  && make -j`nproc` CROSS_COMPILE=$TARGET_TRIPLET- SCP=/dev/null BL31=/software/firmware/build/sun50i_h6/release/bl31.bin

RUN cd /software/kernel \
  && make -j`nproc` orangepi_defconfig ARCH=arm64 CROSS_COMPILE=$TARGET_TRIPLET- \
  && make -j`nproc` ARCH=arm64 CROSS_COMPILE=$TARGET_TRIPLET-

RUN cd /software/glibc && mkdir build && cd build \
  && ../configure --prefix=/usr --host=$TARGET_TRIPLET --disable-mathvec CFLAGS="-O2" CC=$TARGET_TRIPLET-gcc AR=$TARGET_TRIPLET-ar CXX=$TARGET_TRIPLET-g++ \
  && make -j`nproc` CC=$TARGET_TRIPLET-gcc AR=$TARGET_TRIPLET-ar CXX=$TARGET_TRIPLET-g++

RUN cd /software/busybox \
  && make -j`nproc` CROSS_COMPILE=$TARGET_TRIPLET- defconfig \
  && sed -i 's/CONFIG_SHA1_HWACCEL=y/CONFIG_SHA1_HWACCEL=n/' .config \
  && sed -i 's/CONFIG_SHA256_HWACCEL=y/CONFIG_SHA256_HWACCEL=n/' .config \
  && sed -i 's/CONFIG_PREFIX=".\/_install"/CONFIG_PREFIX="\/software\/fs\/root"/' .config \
  && make -j`nproc` CROSS_COMPILE=$TARGET_TRIPLET-

RUN mkdir -p /software/fs/root && cd /software/fs/root \
  && mkdir -p bin etc lib lib64 sbin usr sys dev proc mnt/root

COPY --chmod=644 --chown=root ./etc/* /software/fs/root/etc
RUN cd /software/fs/root/etc && dos2unix *

RUN cd /software/kernel \
  && make -j`nproc` ARCH=arm64 CROSS_COMPILE=$TARGET_TRIPLET- INSTALL_MOD_PATH=/software/fs/root modules_install \
  && make -j`nproc` ARCH=arm64 CROSS_COMPILE=$TARGET_TRIPLET- INSTALL_HDR_PATH=/software/fs/root/usr headers_install

RUN cd /software/glibc/build \
  && make DESTDIR=/software/fs/root install \
  && cd /software/fs/root && rm usr/lib64/*.a usr/lib64/*.o

RUN cd /software/busybox && make -j`nproc` CROSS_COMPILE=$TARGET_TRIPLET- install

# ---

FROM multiarch/alpine:aarch64-v3.11 AS emulator

WORKDIR /software

COPY --from=builder /software/fs fs
COPY --from=builder /software/bootloader/u-boot-sunxi-with-spl.bin bootloader/u-boot-sunxi-with-spl.bin

CMD ["sleep", "infinity"]

# RUN chroot fs/root ls -al
#
# # NOTE(annad): Rootfs fork
# RUN cp -rf /software/fs/ram /software/fs/root \
#   && cd /software/fs/root && mkdir -p boot \
#   && cp -rf /software/kernel/arch/arm64/boot/Image /software/fs/root/boot \
#   && cp -rf /software/kernel/arch/arm64/boot/dts/allwinner/sun50i-h6-orangepi-3-lts.dtb /software/fs/root/boot
#
# # ---
#
# FROM alpine:3.20 AS assembler
#
# WORKDIR /software
#
# COPY --from=builder /software/fs fs
# COPY --from=builder /software/bootloader/u-boot-sunxi-with-spl.bin bootloader/u-boot-sunxi-with-spl.bin
#
# RUN apk update --no-cache \
#   && apk add u-boot-tools e2fsprogs
#
# COPY --chmod=755 ./init /software/fs/ram/init
# COPY --chmod=644 ./boot.cmd /software/fs/root/boot
#
# RUN cd /software/fs && dos2unix ram/init root/boot/boot.cmd
#
# RUN cd /software/fs/ram \
#   && find . | cpio -H newc -ov --owner root:root > ../initramfs.cpio \
#   && cd .. && gzip initramfs.cpio \
#   && mkimage -A arm -T ramdisk -n uInitrd -d initramfs.cpio.gz uInitrd
#
# RUN cd /software/fs/root/boot \
#   && mkimage -C none -A arm -T script -d boot.cmd boot.scr \
#   && cp /software/fs/uInitrd .
#
# RUN dd if=/dev/zero bs=1M count=2 of=DISK.ISO \
#   && dd conv=notrunc if=bootloader/u-boot-sunxi-with-spl.bin bs=1024 seek=8 of=DISK.ISO
#
# RUN dd if=/dev/zero bs=1M count=510 of=DISK1.ISO \
#   && mkfs.ext2 -L BOOT DISK1.ISO
#
# RUN --security=insecure mount DISK1.ISO /tmp && cp -rf /software/fs/root/* /tmp && umount /tmp
#
# RUN dd if=DISK1.ISO conv=notrunc oflag=append bs=1M seek=2 of=DISK.ISO
#
# # TODO(annad): Change this part
# RUN printf "o\nn\np\n1\n4096\n\nw\n\n" | fdisk DISK.ISO || true
#
# # ---
#
# FROM scratch
#
# COPY --from=assembler /software/DISK.ISO FLAMME.ISO

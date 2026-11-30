

apt install \
  va-driver-all \
  intel-gpu-tools \
  vainfo







# firmware-intel-graphics	Intel GPU 固件
# intel-media-va-driver	Intel VA-API 媒体驱动
# vainfo	查看硬件解码能力
# intel-gpu-tools	GPU 使用情况及调试



https://www.nvidia.cn/drivers/details/285589/
wget https://cn.download.nvidia.com/XFree86/Linux-x86_64/620.73.04/NVIDIA-Linux-x86_64-620.73.04.run



# What ProxMenux runs under the hood (you don't have to type this):
sh NVIDIA-Linux-x86_64-VERSION.run \
  --no-questions \
  --ui=none \
  --disable-nouveau \
  --no-nouveau-check \
  --dkms



dkms autoinstall
dkms status

nvidia-kernel-dkms

depmod -a
modprobe nvidia
modprobe nvidia_uvm
nvidia-smi

# 直通后
sudo systemctl disable --now nvidia-powerd.service nvidia-hibernate.service nvidia-resume.service nvidia-suspend.service nvidia-suspend-then-hibernate.service

echo "blacklist nvidia" > /etc/modprobe.d/blacklist-nvidia.conf
echo "blacklist nvidia_drm" >> /etc/modprobe.d/blacklist-nvidia.conf
echo "blacklist nvidia_modeset" >> /etc/modprobe.d/blacklist-nvidia.conf

update-initramfs -u -k all
reboot

cat <<'EOF' | tee /etc/modprobe.d/blacklist-nvidia-passthrough.conf
blacklist nvidia
blacklist nvidia_drm
blacklist nvidia_modeset
blacklist nvidia_uvm
install nvidia /bin/false
install nvidia_drm /bin/false
install nvidia_modeset /bin/false
install nvidia_uvm /bin/false
softdep nvidia pre: vfio-pci
EOF

update-initramfs -u -k all
reboot
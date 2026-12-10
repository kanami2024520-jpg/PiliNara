# 本地 AUR 安装（不发布到 AUR）

这个目录里的 `PKGBUILD` 仍然使用包名 `pilinara`，但源码指向 fork 的
`2.2.1-enhanced.1` 标签。安装后会替换当前的 `pilinara`，并且不会向 AUR
提交任何内容。

## 安装

```bash
git clone https://github.com/kanami2024520-jpg/PiliNara.git
cd PiliNara/packaging/aur
paru -Bi .
```

或者：

```bash
makepkg -si
```

AUR 包本身就是源码构建，所以安装时会在本机通过 `fvm` 编译 Flutter Linux
应用；GitHub Actions 只用于验证构建能通过。

## 避免被官方包覆盖

本地包的版本是 `1:2.2.1-2`，比当前的 `1:2.2.1-1` 新。以后如果
archlinuxcn/AUR 发布更高版本，pacman 可能会把它当成升级替换掉。可以在
`/etc/pacman.conf` 中加入：

```ini
IgnorePkg = pilinara
```

## 更新

修改源码并推送新 tag 后，更新 `PKGBUILD` 里的 `#tag=`，再执行一次
`paru -Bi .` 即可。

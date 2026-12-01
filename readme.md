This is a *fork* of Laravel Homestead. The original repository can be found at https://github.com/laravel/homestead

## Introduction

Laravel Homestead is an official, pre-packaged Vagrant box that provides you a wonderful development environment without requiring you to install PHP, a web server, or any other server software on your local machine. No more worrying about messing up your operating system! Vagrant boxes are completely disposable. If something goes wrong, you can destroy and re-create the box in minutes!

Homestead runs on any Windows, Mac, or Linux system, and includes the Nginx web server, PHP, MySQL, Postgres, Redis, Memcached, Node, and all of the other goodies you need to develop amazing Laravel applications.

Official documentation [is located here](https://laravel.com/docs/homestead).

#### Components

Homestead is made up of 2 different projects. The first is this repo which is the *Homestead application* itself. The application is a wrapper around Vagrant which is an API consumer of a virtualization hypervisor, or provider such as Virtualbox, Hyper-V, VMware, Or Parallels. The second part of Homestead is *Settler*, which is essentially JSON & Bash scripts to turn a minimalistic Ubuntu OS into what we call *Homestead base box*. Homestead and Settler (AKA *Homestead Base / Base Box*) combined give you the Homestead development environment.

> When you run `vagrant up` for the first time Vagrant will download the large base box from Vagrant cloud. The base box is the output from Settler. The base box will be stored at `~/.vagrant.d/` and copied to the folder you ran vagrant up command from in a hidden folder named `.vagrant`. This is what allows vagrant to create a VM and destroy it quickly and without having to download the large base box again.

##### Current versions
| Ubuntu LTS | Settler Version | Homestead Version | Branch    | Status               |
|------------|-----------------|-------------------|-----------|----------------------|
| 22.04      | 14.x            | 15.x              | `main`    | Development/Unstable |
| 22.04      | 14.x            | 15.x              | `release` | Stable               |

## Building the base box

The base box is built with [Packer](https://developer.hashicorp.com/packer) from a [chef/bento](https://github.com/chef/bento) checkout, using [Settler](https://github.com/svpernova09/settler)'s provisioning script in place of bento's cleanup step. Settler has one script per distribution (`scripts/ubuntu.sh`), and it detects the architecture at runtime, so every build below uses the same script.

### Prerequisites

Clone Settler and bento next to each other:

```
~/Code/settler
~/Code/bento
```

Then link Settler's script into bento. Do this before **every** build: it restores bento's templates and hard-links the current `scripts/ubuntu.sh` into bento. The `cmp` confirms that bento has the current copy.

```sh
cd ~/Code/settler && ./bin/verify-scripts.sh && ./bin/link-to-bento.sh \
  && cmp scripts/ubuntu.sh ../bento/packer_templates/scripts/ubuntu/homestead.sh && echo "bento has the current script"
```

Each build writes its box to `~/Code/bento/builds/build_complete/`. Packer's `-force` overwrites a previous box of the same name, so move any box you want to keep out of that directory first.

### Parallels, arm64 (Apple Silicon Mac)

Requires Parallels Desktop Pro/Business, Packer, and Vagrant with `vagrant-parallels` 2.4.10 or newer.

Run this from a regular terminal window, **not** tmux or screen: macOS's Local Network privacy blocks Packer from reaching the VM when it is started from a session that launchd owns, such as tmux. The terminal app needs to be enabled under *System Settings → Privacy & Security → Local Network*. The 26.04 installer downloads updates before it starts SSH, so allow a long SSH timeout.

```sh
cd ~/Code/bento && packer build -force -only=parallels-iso.vm -var ssh_timeout=60m \
  -var-file=os_pkrvars/ubuntu/ubuntu-26.04-aarch64.pkrvars.hcl ./packer_templates
```

Output: `builds/build_complete/ubuntu-26.04-aarch64.parallels.box` (about 30 minutes).

### VirtualBox, amd64 (x86_64 Linux host)

Requires VirtualBox 7.2+ and Packer. Use HashiCorp's Vagrant 2.4.9 or newer to test the box: older distro-packaged Vagrant releases cannot drive VirtualBox 7.1+.

On Linux kernels 6.12 and newer, KVM takes VT-x when its module loads, and VirtualBox then fails with `VERR_VMX_IN_VMX_ROOT_MODE`. Boot with `kvm.enable_virt_at_load=0` (e.g. `sudo grubby --update-kernel=ALL --args="kvm.enable_virt_at_load=0"`) so that KVM only takes VT-x while a KVM guest is running. VirtualBox and KVM VMs still can't run at the same time, so halt one before you start the other.

```sh
cd ~/Code/bento && packer build -force -only=virtualbox-iso.vm \
  -var-file=os_pkrvars/ubuntu/ubuntu-26.04-x86_64.pkrvars.hcl ./packer_templates
```

Output: `builds/build_complete/ubuntu-26.04-x86_64.virtualbox.box` (about 40 minutes).

### libvirt (QEMU/KVM), amd64 (x86_64 Linux host)

Requires QEMU with KVM, OVMF (EDK2) UEFI firmware, Packer, and `vagrant-libvirt` to test the box. bento's defaults assume firmware under `/usr/local/share/qemu`, so pass your distribution's paths. The paths below are Fedora's; on Debian/Ubuntu they are `/usr/share/OVMF/OVMF_CODE_4M.fd` and `/usr/share/OVMF/OVMF_VARS_4M.fd`.

```sh
cd ~/Code/bento && packer build -force -only=qemu.vm -var qemu_accelerator=kvm \
  -var qemu_efi_firmware_code=/usr/share/edk2/ovmf/OVMF_CODE.fd \
  -var qemu_efi_firmware_vars=/usr/share/edk2/ovmf/OVMF_VARS.fd -var headless=true \
  -var-file=os_pkrvars/ubuntu/ubuntu-26.04-x86_64.pkrvars.hcl ./packer_templates
```

Output: `builds/build_complete/ubuntu-26.04-x86_64.libvirt.box` (about 30 minutes).

### Testing a box

A successful `packer build` does not prove the box works: the provisioning script runs without `set -e`, so a single command can fail without stopping the build. Add the box locally, bring Homestead up on it, and run Settler's smoke test inside the VM:

```sh
vagrant box add --force --name settler/ubuntu-26.04 ~/Code/bento/builds/build_complete/<box file>
```

In `Homestead.yaml`, point at the local box and set the matching provider (`parallels`, `virtualbox` or `libvirt`). `SpeakFriendAndEnter` skips Homestead's box version constraint, which a locally added box with no version cannot meet:

```yaml
box: settler/ubuntu-26.04
SpeakFriendAndEnter: "1"
provider: parallels
```

```sh
vagrant up
vagrant ssh -c 'bash -s' < ~/Code/settler/bin/smoke-test.sh
```

The smoke test expects the box's default MySQL, so its MySQL checks fail when the `mariadb` feature is enabled. Record each box's checksum (`shasum -a 256 <box file>`) for publishing.

## Developing Homestead

To keep any in-development changes separate from other Homestead installations, create a new project and install
Homestead from composer, forcing it to use a git checkout.

```
$ mkdir homestead && \
    cd homestead && \
    composer require --prefer-source laravel/homestead:dev-main
```

After it's complete, `vendor/laravel/homestead` will be a git checkout and can be used normally.

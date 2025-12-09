# Nym VPN Client IPK Builder for OpenWRT

## What This Does

Builds **static musl binaries** of nym-vpn-client using Docker, then packages them into **OpenWRT IPK files** that can be installed via LuCI.

### Key Differences from Old Gateway Builder

| Old Gateway (2022) | New VPN Client (2024+) |
|-------------------|----------------------|
| `cross build` locally | Docker with `messense/rust-musl-cross` |
| Single binary | Two binaries: `nym-vpnd` + `nym-vpnc` |
| Vendored OpenSSL | Native libmnl + libnftnl static libs |
| No service management | procd init scripts + UCI config |
| Basic musl deps | WireGuard kernel module required |

## Prerequisites

- **Docker Desktop** (check `/Applications/Docker.app` if `docker command not found`)
- **git** (to clone nym-vpn-client repo)
- **tar** (for IPK packaging)

## Usage

### Quick Start: Build Everything

```bash
./package-vpn-client.sh all
```

This will:
1. Clone/update nym-vpn-client repo
2. Build for 3 architectures using Docker
3. Package into IPK format
4. Place files in `builds/` directory

### Step-by-Step

```bash
# Just compile binaries
./package-vpn-client.sh build

# Just create IPK packages (if binaries already exist)
./package-vpn-client.sh package

# Clean up intermediate files
./package-vpn-client.sh clean
```

## Output Files

After running, you'll get:

```
builds/
├── nym-vpn_<version>_aarch64_generic.ipk      # 64-bit ARM (RT3200, etc)
├── nym-vpn_<version>_arm_cortex-a9.ipk         # ARMv7 (older routers)
└── nym-vpn_<version>_arm_arm926ej-s.ipk        # Soft-float ARM (BCM5301X)
```

## Installing on OpenWRT

### Via LuCI (Web Interface)

1. Go to **System → Software**
2. Click **Upload Package**
3. Select your `.ipk` file
4. Click **Install**

### Via SSH

```bash
scp nym-vpn_*.ipk root@192.168.1.1:/tmp/
ssh root@192.168.1.1
opkg install /tmp/nym-vpn_*.ipk
```

## What Gets Installed

```
/usr/sbin/nym-vpnd              # VPN daemon
/usr/bin/nym-vpnc               # CLI client
/etc/init.d/nym-vpnd            # procd init script
/etc/config/nym-vpn             # UCI configuration
/var/lib/nym-vpn/               # Runtime data
```

## Service Management

```bash
# Enable and start
/etc/init.d/nym-vpnd enable
/etc/init.d/nym-vpnd start

# Check status
ps | grep nym-vpnd

# Configure via UCI
uci set nym-vpn.config.enabled='1'
uci set nym-vpn.config.network='mainnet'
uci commit nym-vpn
```

## Architecture Mapping

| Rust Target | OpenWRT Arch | Docker Image | Routers |
|------------|--------------|--------------|---------|
| `aarch64-unknown-linux-musl` | `aarch64_generic` | `messense/rust-musl-cross:aarch64-musl` | Linksys E8450, Belkin RT3200 |
| `armv7-unknown-linux-musleabihf` | `arm_cortex-a9` | `messense/rust-musl-cross:armv7-musleabihf` | Most modern ARM routers |
| `arm-unknown-linux-musleabi` | `arm_arm926ej-s` | `messense/rust-musl-cross:arm-musleabi` | Asus RT-AC56U, RT-AC68U |

## Creating a Custom Feed

Host the IPK files and add to OpenWRT:

```bash
# On your router
echo "src/gz nym_vpn https://yourdomain.com/openwrt/packages" >> /etc/opkg/customfeeds.conf
opkg update
opkg install nym-vpn
```

## Troubleshooting

### Docker Not Found

```bash
# Check if Docker Desktop is running
open /Applications/Docker.app

# Or symlink docker binaries
export PATH="/Applications/Docker.app/Contents/Resources/bin:$PATH"
```

### Build Fails: "protoc not found"

The Docker image includes protoc 30.2. If you see this error, the Docker build isn't running correctly.

### Binary Too Large

Static musl binaries with libmnl + libnftnl are ~6-10MB. This is expected. Strip symbols if needed:

```bash
strip --strip-all nymvpnbuilder/binaries/*/nym-vpnd
strip --strip-all nymvpnbuilder/binaries/*/nym-vpnc
```

### IPK Won't Install: "Depends: kmod-wireguard"

Install WireGuard first:

```bash
opkg update
opkg install kmod-wireguard wireguard-tools
```

## Why Nightly Rust Works Here

The Docker image (`messense/rust-musl-cross`) can use **any Rust version** you want. Just modify the Dockerfile or use rustup inside the container:

```bash
docker run --rm -it messense/rust-musl-cross:aarch64-musl bash
rustup install nightly
rustup default nightly
```

Then rebuild. OpenWRT doesn't care - it's getting **pre-compiled static binaries**.

## Files in This Repo

- `package-vpn-client.sh` - Main build script (this is what you run)
- `package-gateway.sh` - Old gateway builder (deprecated, has path bugs)
- `basefiles/control/*` - Old control file templates
- `builds/` - Output directory for IPK files
- `nymvpnbuilder/` - Build workspace (auto-created)

## Known Issues

1. **Path bug in old script** (line 65): Embeds full paths in tarball. Fixed in new script.
2. **Docker permission issues**: If build fails with permission errors, check Docker Desktop settings for file sharing.
3. **Cross-compile failures**: The Docker image handles all toolchain setup. If it fails, check Docker logs.

## Next Steps

After building IPKs:
1. Test on actual hardware
2. Create GitHub Actions CI for automated builds
3. Set up package repository with Packages.gz index
4. Add update mechanism (opkg can handle this natively)

---

**TL;DR**: Run `./package-vpn-client.sh all` and you get IPK files that "just fucking work" on OpenWRT.

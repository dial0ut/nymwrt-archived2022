#!/bin/bash
set -e

# Nym VPN Client IPK Builder for OpenWRT
# Combines Docker-based cross-compilation with IPK packaging

ROOT_PATH=$(pwd)
VPN_BUILD_DIR=$ROOT_PATH/nymvpnbuilder
DOCKER_IMAGE="messense/rust-musl-cross:latest"

# OpenWRT target architectures
# Format: "rust_target:openwrt_arch:docker_arch"
TARGETS=(
    "aarch64-unknown-linux-musl:aarch64_generic:aarch64-musl"
    "armv7-unknown-linux-musleabihf:arm_cortex-a9:armv7-musleabihf"
    "arm-unknown-linux-musleabi:arm_arm926ej-s:arm-musleabi"
)

NYM_VERSION=""
REPO_URL="https://github.com/dial0ut/nym-vpn-client.git"
BRANCH="feature/nym-kernel-wg"

# Colors for logging
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

BuildVPNClient() {
    log_info "Setting up build environment..."

    mkdir -p $VPN_BUILD_DIR

    if [ ! -d $VPN_BUILD_DIR/nym-vpn-client ]; then
        log_info "Cloning nym-vpn-client repo..."
        git clone $REPO_URL $VPN_BUILD_DIR/nym-vpn-client
    fi

    cd $VPN_BUILD_DIR/nym-vpn-client
    git fetch origin
    git checkout $BRANCH
    git pull origin $BRANCH

    # Get version from Cargo.toml or git tag
    NYM_VERSION=$(grep '^version = ' nym-vpn-core/Cargo.toml | head -1 | sed 's/version = "\(.*\)"/\1/')
    log_info "Building version: $NYM_VERSION"

    # Pull latest Docker image
    log_info "Pulling Docker build environment..."
    docker pull $DOCKER_IMAGE 2>&1

    # Build for each target
    for target_spec in "${TARGETS[@]}"; do
        IFS=":" read -r rust_target openwrt_arch docker_arch <<< "$target_spec"

        log_info "Building for $rust_target ($openwrt_arch)..."

        # Run the cross-compile script inside Docker
        docker run --rm \
            -v "$VPN_BUILD_DIR/nym-vpn-client:/home/rust/src" \
            -v "$VPN_BUILD_DIR/target:/home/rust/src/target" \
            -e TARGET=$rust_target \
            $DOCKER_IMAGE:$docker_arch \
            bash -c "cd /home/rust/src && bash scripts/cross-compile-musl.sh" 2>&1

        # Copy binaries to organized structure
        mkdir -p $VPN_BUILD_DIR/binaries/$openwrt_arch
        cp $VPN_BUILD_DIR/nym-vpn-client/nym-vpn-core/target/$rust_target/release/nym-vpnd \
           $VPN_BUILD_DIR/binaries/$openwrt_arch/
        cp $VPN_BUILD_DIR/nym-vpn-client/nym-vpn-core/target/$rust_target/release/nym-vpnc \
           $VPN_BUILD_DIR/binaries/$openwrt_arch/

        log_info "Binaries ready for $openwrt_arch"
    done

    cd $ROOT_PATH
}

StructureOPKG() {
    log_info "Structuring IPK packages..."

    for target_spec in "${TARGETS[@]}"; do
        IFS=":" read -r rust_target openwrt_arch docker_arch <<< "$target_spec"

        BUILD_DIR=$VPN_BUILD_DIR/nym-vpn_${NYM_VERSION}_${openwrt_arch}

        log_info "Packaging $openwrt_arch..."

        # Create directory structure
        mkdir -p $BUILD_DIR/{data,control}
        mkdir -p $BUILD_DIR/data/{usr/sbin,usr/bin,etc/init.d,etc/config,var/lib/nym-vpn}

        # Copy binaries
        cp $VPN_BUILD_DIR/binaries/$openwrt_arch/nym-vpnd $BUILD_DIR/data/usr/sbin/
        cp $VPN_BUILD_DIR/binaries/$openwrt_arch/nym-vpnc $BUILD_DIR/data/usr/bin/
        chmod +x $BUILD_DIR/data/usr/sbin/nym-vpnd
        chmod +x $BUILD_DIR/data/usr/bin/nym-vpnc

        # Create procd init script
        cat > $BUILD_DIR/data/etc/init.d/nym-vpnd <<'EOF'
#!/bin/sh /etc/rc.common

START=99
STOP=10
USE_PROCD=1

start_service() {
    procd_open_instance
    procd_set_param command /usr/sbin/nym-vpnd
    procd_set_param respawn 3600 5 5
    procd_set_param stdout 1
    procd_set_param stderr 1
    procd_close_instance
}

stop_service() {
    killall nym-vpnd
}
EOF
        chmod +x $BUILD_DIR/data/etc/init.d/nym-vpnd

        # Create UCI config file
        cat > $BUILD_DIR/data/etc/config/nym-vpn <<'EOF'
config nym-vpn 'config'
    option enabled '0'
    option network 'mainnet'
EOF

        # Create control files
        cat > $BUILD_DIR/control/postinst <<'EOF'
#!/bin/sh
[ -x /etc/uci-defaults/nym-vpn ] && /etc/uci-defaults/nym-vpn
exit 0
EOF
        chmod +x $BUILD_DIR/control/postinst

        cat > $BUILD_DIR/control/prerm <<'EOF'
#!/bin/sh
/etc/init.d/nym-vpnd stop
/etc/init.d/nym-vpnd disable
exit 0
EOF
        chmod +x $BUILD_DIR/control/prerm

        # Package data and get size
        cd $BUILD_DIR/data
        tar -czf ../data.tar.gz .
        cd ..

        DATA_SIZE=$(stat -f%z data.tar.gz 2>/dev/null || stat -c%s data.tar.gz)
        EPOCH=$(date +%s)

        # Create control file
        cat > $BUILD_DIR/control/control <<EOF
Package: nym-vpn
Version: $NYM_VERSION
Depends: kmod-wireguard, ip-full, kmod-nft-core
Source: feeds/nym/nym-vpn
SourceName: nym-vpn
License: Apache-2.0 MIT
Section: net
SourceDateEpoch: $EPOCH
Maintainer: Hans Bricks <hans@dialout.net>
Architecture: $openwrt_arch
Installed-Size: $DATA_SIZE
Description: Nym VPN Client for OpenWRT with kernel-level WireGuard support
EOF

        # Package control
        cd $BUILD_DIR/control
        tar -czf ../control.tar.gz .
        cd ..

        # Create debian-binary
        echo "2.0" > debian-binary

        log_info "Control and data archives created for $openwrt_arch"
    done

    cd $ROOT_PATH
}

PackageIPKS() {
    log_info "Creating IPK packages..."

    cd $VPN_BUILD_DIR
    for pkg_dir in ./nym-vpn_*; do
        [ -d "$pkg_dir" ] || continue

        pkg_name=$(basename "$pkg_dir")
        log_info "Packaging $pkg_name.ipk..."

        cd "$pkg_dir"
        tar -czf ../${pkg_name}.ipk debian-binary control.tar.gz data.tar.gz
        cd ..

        log_info "Created ${pkg_name}.ipk"
    done

    cd $ROOT_PATH
}

MoveIPKS() {
    log_info "Moving IPKs to builds/ directory..."

    mkdir -p $ROOT_PATH/builds
    mv $VPN_BUILD_DIR/*.ipk $ROOT_PATH/builds/ 2>&1 || log_warn "No IPK files to move"

    log_info "Build complete! IPK files:"
    ls -lh $ROOT_PATH/builds/*.ipk 2>/dev/null || log_error "No IPK files found"
}

CleanBuildArtifacts() {
    log_warn "Cleaning build artifacts..."
    rm -rf $VPN_BUILD_DIR/nym-vpn_*
    log_info "Cleanup complete"
}

# Main execution
case "${1:-all}" in
    build)
        BuildVPNClient
        ;;
    package)
        StructureOPKG
        PackageIPKS
        MoveIPKS
        ;;
    clean)
        CleanBuildArtifacts
        ;;
    all)
        BuildVPNClient
        StructureOPKG
        PackageIPKS
        MoveIPKS
        log_info "🎉 All done! Check builds/ for your IPK files"
        ;;
    *)
        echo "Usage: $0 {build|package|clean|all}"
        echo "  build   - Compile binaries using Docker"
        echo "  package - Create IPK packages from binaries"
        echo "  clean   - Remove build artifacts"
        echo "  all     - Do everything (default)"
        exit 1
        ;;
esac

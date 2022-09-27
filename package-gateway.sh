GATEWAY_BUILD_DIR="./nymgatewaybuilder"

# ensure that rustup has each target toolchain
target="aarch64-unknown-linux-musl"
# theses are possible targets, right now this script buitds
targets=("aarch64-unknown-linux-musl" "arm-unknown-linux-musleabi" "armv7-unknown-linux-musleabi")
nym_version=""

BuildGateway() {
    if [ ! -d $GATEWAY_BUILD_DIR ]
    then
        mkdir $GATEWAY_BUILD_DIR
    fi

    if [ ! -d $GATEWAY_BUILD_DIR/nym ]
    then
        git clone https://github.com/nymtech/nym.git $GATEWAY_BUILD_DIR/nym
    fi
set -x
    nym_version=""
    ( cd $GATEWAY_BUILD_DIR/nym ; git stash && git checkout develop && git pull )
    nym_version=$(cd $GATEWAY_BUILD_DIR/nym ; git tag | grep -P '^v(\d+\.)?(\d+\.)?(\*|\d+)$' | sort -g | tail -1 )

    ( cd $GATEWAY_BUILD_DIR/nym ; git checkout tags/$nym_version )

    # add openssl packages
    ( cd $GATEWAY_BUILD_DIR/nym/gateway ; if [ ! $(grep -Fxq 'openssl-sys = { version = \"0.9.72\", optional = true, features = \[\"vendored\"\] }' Cargo.toml) ] ; then sed -i '/\[dependencies\]/a openssl-sys = { version = \"0.9.72\", optional = true, features = \[\"vendored\"\] }' Cargo.toml ; fi )
    ( cd $GATEWAY_BUILD_DIR/nym/gateway ; if [ ! $(grep -Fxq 'openssl = { version = \"0.10.37\", optional = true, features = \[\"vendored\"\] }' Cargo.toml) ] ; then sed -i '/\[dependencies\]/a openssl = { version = \"0.10.37\", optional = true, features = \[\"vendored\"\] }' Cargo.toml ; fi )
    # add vendored openssl feature flag
    ( cd $GATEWAY_BUILD_DIR/nym/gateway ;  if [ ! $(grep -Fxq 'vendored-openssl = \[\"openssl/vendored\"\]' Cargo.toml) ]; then  sed -i '/\[features\]/a vendored-openssl = [\"openssl\/vendored\"]' Cargo.toml; fi )

    # compile gateway with target
    for i in ${targets[@]}; do
        ( cd $GATEWAY_BUILD_DIR/nym/gateway ; cross build --bin nym-gateway --release --target $(echo $i) --features vendored-openssl )

        # copy binaries to target directory
        mkdir $GATEWAY_BUILD_DIR/target
        mkdir $GATEWAY_BUILD_DIR/target/$(echo $i) 
        cp $GATEWAY_BUILD_DIR/nym/target/$(echo $i)/release/nym-gateway $GATEWAY_BUILD_DIR/target/$(echo $i)
    done
}

StructureOPKG() {
    set -x
    # $i is the target
    # $2 is the version number
    # $3 is the compiled binary location
    ## edit the PATH to gatewaybuildir
    cd $GATEWAY_BUILD_DIR/target
    for i in *; do 
        IFS="-" read -a targetArr <<< "$i"
        echo "architecture:"
        echo "${targetArr[0]}" 
        BUILD_DIR=../nym_$(echo $nym_version)_$(echo "${targetArr[0]}")_generic &&
        mkdir -p $BUILD_DIR/{data,control} && echo "setting up ${i} ...!" || echo "wtf????"
        mkdir -p $BUILD_DIR/data/{etc,usr}
        mkdir -p $BUILD_DIR/data/usr/bin
        mkdir -p $BUILD_DIR/data/etc/init.d
        BINDIR=$BUILD_DIR/data/usr/bin

        mv ${i}/nym-gateway $BINDIR/
        
        tar -zcvf $(echo $BUILD_DIR).ipkg $(echo $BUILD_DIR)
    done
}
    #BINDIR=$BUILD_DIR/data/usr/bin
    #cp $3 $BINDIR/


BuildGateway
StructureOPKG


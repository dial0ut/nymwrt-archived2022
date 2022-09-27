ROOT_PATH=$(pwd)
GATEWAY_BUILD_DIR=$ROOT_PATH/nymgatewaybuilder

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
    cd $ROOT_PATH
}

StructureOPKG() {
    set -x
    # $i is the target
    # $2 is the version number
    # $3 is the compiled binary location
    ## edit the PATH to gatewaybuildir
    cd $GATEWAY_BUILD_DIR/target
    for i in *; do 
        cd $GATEWAY_BUILD_DIR/target
        IFS="-" read -r -a targetArr <<< "$i"
        arch=$(echo "${targetArr[0]}")_generic
        BUILD_DIR=$GATEWAY_BUILD_DIR/nym_$(echo $nym_version)_$(echo $arch)
        mkdir -p $BUILD_DIR/{data,control} && echo "setting up ${i} ...!" || echo "wtf????"
        mkdir -p $BUILD_DIR/data/{etc,usr}
        mkdir -p $BUILD_DIR/data/usr/bin
        mkdir -p $BUILD_DIR/data/etc/init.d
        BINDIR=$BUILD_DIR/data/usr/bin

        mv ${i}/nym-gateway $BINDIR/

        # get Installed-Size for control file
        tar -zcvf $BUILD_DIR/data.tar.gz $BUILD_DIR/data
        IFS=" " read -r -a SizeArr <<< "$(file $BUILD_DIR/data.tar.gz)"
        
        # get SourceDateEpoch for control file
        epoch="$(stat --format='%.Y' $BUILD_DIR/data.tar.gz)"

        # Temaplating for control file 
        export NYM_GATEWAY_COMPILED_VERSION=$nym_version
        export NYM_GATEWAY_COMPILED_TIME=$epoch
        export NYM_GATEWAY_COMPILED_DATA_SIZE=${SizeArr[-1]}
        export NYM_GATEWAY_COMPILED_ARCHITECTURE=$arch
        echo "------------------------------------------------------"
        echo $NYM_GATEWAY_COMPILED_VERSION $NYM_GATEWAY_COMPILED_TIME $NYM_GATEWAY_COMPILED_DATA_SIZE $NYM_GATEWAY_COMPILED_ARCHITECTURE
        echo "------------------------------------------------------"
        cp ../../basefiles/control/* $BUILD_DIR/control
        envsubst  < ../../basefiles/control/control > $BUILD_DIR/control/control
        cd $build_dir
        # compress control
        tar -zcvf control.tar.gz control
    done
    cd $ROOT_PATH
}

PackageIPKS() {
    cd $GATEWAY_BUILD_DIR
    for i in ./nym_*; do
        cd $i
        echo $i
        tar -zcvf ../$(echo $i).ipk *
        cd ..
    done
    cd $ROOT_PATH
}

MoveIPKS() {
    for i in $GATEWAY_BUILD_DIR/*.ipk; do
        mv $i builds/
    done
    cd $ROOT_PATH
}

#BuildGateway
#StructureOPKG
PackageIPKS
MoveIPKS


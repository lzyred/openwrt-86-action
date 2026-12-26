FROM debian:bookworm-slim
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    build-essential bash git ca-certificates curl wget file gawk gettext unzip rsync \
    python3 python3-setuptools python3-pyelftools python3-dev python-is-python3 \
    libncurses-dev libssl-dev zlib1g-dev libelf-dev libtool libgmp-dev libmpc-dev libmpfr-dev \
    bison flex patch quilt subversion gcc-multilib g++-multilib clang llvm lld \
    bzip2 xz-utils zstd zip time swig pkgconf ccache cmake ninja-build \
    jq genisoimage qemu-utils cpio device-tree-compiler help2man texinfo locales \
    libfuse-dev libglib2.0-dev libreadline-dev libltdl-dev libnsl-dev libyaml-dev \
    autoconf automake autopoint gperf intltool scons squashfs-tools xmlto xxd \
    && rm -rf /var/lib/apt/lists/*
RUN useradd -m builder && mkdir /work && chown builder:builder /work
USER builder
ENV LANG=C.UTF-8
WORKDIR /work

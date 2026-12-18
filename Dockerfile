# Pinned M1 build image: Ubuntu 24.04 + pinned emsdk/vcpkg (versions in VERSIONS.lock).
# The image carries the toolchain; source+data are fetched at build time so pins stay single-sourced.
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive TZ=Etc/UTC

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl git python3 python3-pip pkg-config \
    build-essential cmake ninja-build \
    autoconf automake libtool meson \
    nodejs npm tesseract-ocr \
    tar bzip2 xz-utils lbzip2 zip unzip \
    sudo file less wget \
 && rm -rf /var/lib/apt/lists/*

# non-root builder (matches GitHub-runner style file ownership)
RUN useradd -m -s /bin/bash builder && \
    mkdir -p /pkg /work /out && chown -R builder:builder /pkg /work /out
USER builder
WORKDIR /pkg

# copy the build package in (VERSIONS.lock + scripts drive everything)
COPY --chown=builder:builder . /pkg/

ENV WORKDIR=/work OUTDIR=/out LOGDIR=/out/logs MARKDIR=/out/markers \
    EMSDK_DIR=/work/emsdk VCPKG_DIR=/work/vcpkg

# run-all.sh = the staged pipeline (NOT ./build.sh: that is the outer
# docker-build driver and would recurse). Stage selection via ONLY_STAGES /
# BUILD_TARGETS env (see build.sh --stage, README.md).
# Real bash syntax gate: image build fails here if any script is invalid.
# (bash -n only parses; nothing executes at image-build time.)
# tesseract-ocr above is required by scripts/browser-smoke.mjs (menu OCR);
# without it the browser test correctly fails closed (see README).
RUN chmod +x run-all.sh scripts/*.sh \
 && bash -n run-all.sh && bash -n scripts/*.sh && echo "bash -n gate passed" \
 && node --check scripts/browser-smoke.mjs && echo "node --check gate passed" \
 && python3 -m py_compile scripts/build_report.py && echo "py_compile gate passed"
CMD ["./run-all.sh"]

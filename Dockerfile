# syntax=docker/dockerfile:1
#
# Working environment for WSI curation.
#
# Base: python:3.14-slim-trixie. coverslip needs Python 3.14, and its binary
# dependencies (imagecodecs, numpy) only ship glibc wheels, so Alpine is out.
# Everything that needs a compiler or a JDK is done in throwaway stages.

ARG PYTHON_IMAGE=python:3.14-slim-trixie
ARG JAVA_VERSION=21
ARG RCLONE_VERSION=1.76.1
ARG UV_VERSION=0.13.14

FROM rclone/rclone:${RCLONE_VERSION} AS rclone
FROM ghcr.io/astral-sh/uv:${UV_VERSION} AS uv

# --- Java runtime -----------------------------------------------------------
# A jlink-ed runtime is roughly a third the size of Debian's JRE package.
# java.se covers every standard module; the jdk.* extras are the ones
# Bio-Formats' dependencies reach for (Unsafe, extra charsets, TLS curves).
FROM eclipse-temurin:${JAVA_VERSION}-jdk AS java
RUN jlink \
        --add-modules java.se,jdk.unsupported,jdk.charsets,jdk.crypto.ec,jdk.zipfs \
        --strip-debug --no-man-pages --no-header-files --compress=zip-6 \
        --output /opt/jre

# --- Bio-Formats command line tools -----------------------------------------
FROM ${PYTHON_IMAGE} AS bftools
ARG BIOFORMATS_VERSION=8.5.0
ADD https://downloads.openmicroscopy.org/bio-formats/${BIOFORMATS_VERSION}/artifacts/bftools.zip /tmp/bftools.zip
# python's zipfile drops the executable bits, so restore them on the scripts.
RUN python -m zipfile -e /tmp/bftools.zip /opt \
    && rm -f /opt/bftools/*.bat \
    && find /opt/bftools -type f ! -name '*.jar' ! -name '*.xml' \
        -exec chmod 755 {} +

# --- OpenSlide --------------------------------------------------------------
# Debian only packages OpenSlide 3.4.1 (2015). The official openslide-bin
# build is 4.x, bundles all of its dependencies into one library, and is far
# smaller than Debian's package plus its cairo/gdk-pixbuf dependency tree.
FROM ${PYTHON_IMAGE} AS openslide
ARG OPENSLIDE_BIN_VERSION=4.0.1.2
RUN name="openslide-bin-${OPENSLIDE_BIN_VERSION}-linux-$(uname -m)" \
    && python -c 'import sys, urllib.request; urllib.request.urlretrieve(*sys.argv[1:])' \
        "https://github.com/openslide/openslide-bin/releases/download/v${OPENSLIDE_BIN_VERSION}/${name}.tar.xz" \
        /tmp/openslide.tar.xz \
    && python -m tarfile -e /tmp/openslide.tar.xz /tmp \
    && mv "/tmp/${name}" /opt/openslide \
    && find /opt/openslide -name '*.debug' -delete

# --- coverslip (headless: no view/tui extras) -------------------------------
FROM ${PYTHON_IMAGE} AS coverslip
ARG COVERSLIP_REF=master
# Compiler for jpeglib on platforms without a wheel (see below).
RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential \
    && rm -rf /var/lib/apt/lists/*
COPY --from=uv /uv /usr/local/bin/uv
ADD https://github.com/quasarj/coverslip.git#${COVERSLIP_REF} /src/coverslip
WORKDIR /src/coverslip
ENV UV_PROJECT_ENVIRONMENT=/opt/coverslip \
    UV_PYTHON=/usr/local/bin/python3 \
    UV_PYTHON_DOWNLOADS=never \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy
# jpeglib only publishes an x86_64 wheel, and its PyPI sdist is unbuildable
# (it ships no header files), so other platforms build the same release from
# the upstream git tag instead. Everything else comes from uv.lock either way.
ARG TARGETARCH
ARG JPEGLIB_COMMIT=039804ffb96d30cae7c00d76c4c029f4caa73af1
RUN if [ "${TARGETARCH}" = "amd64" ]; then \
        uv sync --frozen --no-dev --no-editable; \
    else \
        uv sync --frozen --no-dev --no-editable --no-install-package jpeglib \
        && uv pip install --python /opt/coverslip/bin/python --no-deps \
            "jpeglib @ https://github.com/martinbenes1996/jpeglib/archive/${JPEGLIB_COMMIT}.tar.gz"; \
    fi

# --- anonymize-slide --------------------------------------------------------
FROM scratch AS anonymize-slide
ARG ANONYMIZE_SLIDE_REF=master
ADD https://github.com/quasarj/anonymize-slide.git#${ANONYMIZE_SLIDE_REF} /

# --- final image ------------------------------------------------------------
FROM ${PYTHON_IMAGE}

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        libtiff-tools \
        libimage-exiftool-perl \
		iputils-ping \
		bind9-dnsutils \
		vim \
		procps \
		htop \
		tmux \
		openssh-server \
		rsync \
    && rm -rf /var/lib/apt/lists/*

COPY --from=java /opt/jre /opt/java
COPY --from=bftools /opt/bftools /opt/bftools
COPY --from=openslide /opt/openslide /opt/openslide
COPY --from=coverslip /opt/coverslip /opt/coverslip
COPY --from=rclone /usr/local/bin/rclone /usr/local/bin/rclone
COPY --from=anonymize-slide /anonymize-slide.py /tags.py /opt/anonymize-slide/
COPY bin/ /usr/local/bin/
COPY bashrc /etc/wsi-bashrc
COPY sshd_config /etc/ssh/wsi_sshd_config

# NO_UPDATE_CHECK stops bftools phoning home on every invocation.
ENV JAVA_HOME=/opt/java \
    PATH=/opt/java/bin:/opt/bftools:/opt/openslide/bin:${PATH} \
    NO_UPDATE_CHECK=1

# /etc/bash.bashrc is read by every interactive bash, whatever uid the
# container runs as, so the prompt also works with `docker run --user`.
RUN ln -s /opt/coverslip/bin/coverslip /usr/local/bin/coverslip \
    && ln -s anonymize-slide /usr/local/bin/anonymize-slide.py \
    && echo /opt/openslide/lib > /etc/ld.so.conf.d/openslide.conf && ldconfig \
    && echo '. /etc/wsi-bashrc' >> /etc/bash.bashrc

# For `wsi-sshd` (sshd as the container's main process, see bin/wsi-sshd).
# - Debian's /etc/profile resets PATH in login shells, which ssh sessions
#   are, so the tool directories from ENV PATH above are added back.
# - sshd insists that /run/sshd exists, even when it is not running as root.
# - The host keys the package generated at install time are deleted: they
#   would be the same in every container. wsi-sshd makes its own.
RUN echo 'PATH=/opt/java/bin:/opt/bftools:/opt/openslide/bin:$PATH' \
        > /etc/profile.d/wsi-path.sh \
    && mkdir -p /run/sshd \
    && rm -f /etc/ssh/ssh_host_*

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Run as posda:fakeposda (1000:2123) rather than root. The ids are fixed so
# files written to shared storage get the ownership the hosts expect.
ARG POSDA_UID=1000
ARG POSDA_GID=2123
RUN groupadd --gid "${POSDA_GID}" fakeposda \
    && useradd --uid "${POSDA_UID}" --gid "${POSDA_GID}" \
        --create-home --shell /bin/bash posda \
    && install -d -o posda -g fakeposda /work /var/lib/wsi-sshd

USER ${POSDA_UID}:${POSDA_GID}
WORKDIR /work
CMD ["bash"]

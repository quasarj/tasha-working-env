# WSI curation working environment

A Docker image with the command-line tools used for whole-slide image (WSI)
curation: inspecting, converting, de-identifying and transferring slides.

## Usage

```sh
make build    # builds registry.dbmi.cloud/wsi-curation-tools:latest
make shell    # opens a shell with the current directory mounted at /work
make push     # pushes the image to the registry
```

Or run it directly:

```sh
docker run --rm -it -v "$PWD:/work" registry.dbmi.cloud/wsi-curation-tools
```

The image is built for `linux/amd64`. On an arm64 machine such as an Apple
Silicon Mac it builds and runs under emulation, which is slower; use
`make build PLATFORM=linux/arm64` for a native local image.

The container starts an interactive bash shell in `/work`. Run `wsi-tools`
inside it to list the available commands.

To use an existing rclone configuration, mount it as well:

```sh
docker run --rm -it \
    -v "$PWD:/work" \
    -v "$HOME/.config/rclone:/home/posda/.config/rclone" \
    registry.dbmi.cloud/wsi-curation-tools
```

The container runs as user `posda` (uid 1000) in group `fakeposda`
(gid 2123), so files written to a mount are owned by `1000:2123`, and the
mounted directory must be writable by that user or group. Override with
`--user "$(id -u):$(id -g)"` if they should be owned by you instead, or
`--user root` if you need to install something.

## Remote shell (sshd)

Run `wsi-sshd` instead of the default shell to use the image as a
long-lived host you connect to with `ssh`, `scp`, `rsync` or an editor's
remote mode:

```sh
docker run -d -p 2222:2222 \
    -v wsi-host-key:/var/lib/wsi-sshd \
    -v "$HOME/.ssh/id_ed25519.pub:/config/ssh/authorized_keys:ro" \
    registry.dbmi.cloud/wsi-curation-tools wsi-sshd

ssh -p 2222 posda@localhost
```

- Log in as `posda` with a key listed in `/config/ssh/authorized_keys`;
  passwords are disabled. sshd runs as `posda` itself, not root, so that is
  the only account there is.
- The host key is generated on first start in `/var/lib/wsi-sshd`
  (`WSI_SSHD_KEY_DIR`). Keep that directory on a volume, or clients see a
  "host key changed" warning whenever the container is recreated.
- Sessions get the container's environment (`PATH`, `JAVA_HOME`, anything
  passed with `-e`), the same as `docker exec` would.
- sshd logs to the container log.

## Tools

| Tool | Version | Commands |
|---|---|---|
| [Bio-Formats](https://www.openmicroscopy.org/bio-formats/) | 8.5.0 | `showinf`, `bfconvert`, `tiffcomment`, `xmlvalid`, ... |
| [OpenSlide](https://openslide.org/) | 4.0.1 | `slidetool`, plus the 3.x names below |
| [libtiff](http://www.simplesystems.org/libtiff/) | 4.7.0 | `tiffinfo`, `tiffdump`, `tiffcp`, `tiffset`, `tiffsplit`, ... |
| [exiftool](https://exiftool.org/) | 13.25 | `exiftool` |
| [anonymize-slide](https://github.com/quasarj/anonymize-slide) | `master` | `anonymize-slide` |
| [coverslip](https://github.com/quasarj/coverslip) | `master` | `coverslip inspect`, `redact`, `scrub`, `verify` |
| [rclone](https://rclone.org/) | 1.76.1 | `rclone` |

Python 3.14 is also available as `python3`. coverslip's libraries live in
their own virtual environment (`/opt/coverslip`), not the system Python.

## Notes

- **`anonymize-slide` modifies slides in place.** Do not run it on your only
  copy of a slide.
- **coverslip is installed headless.** The `view` and `tui` extras are left
  out, so `show`, `tile`, `grid` and the terminal browser are unavailable;
  `inspect`, `redact`, `scrub` and `verify` work.
- **OpenSlide 4 replaced the per-task commands with `slidetool`.** The image
  adds wrappers so `openslide-show-properties`, `openslide-quickhash1sum` and
  `openslide-write-png` keep working.
- **Bio-Formats does not check for updates** (`NO_UPDATE_CHECK=1`). It may
  print an `APLReader ... misbehaving` warning when given a bare relative
  filename; the command still succeeds.

## Build arguments

Versions are pinned in the `Dockerfile` and can be overridden with
`--build-arg`, passed through `make` as `BUILD_ARGS`. The image name, tag
and target platform are the `IMAGE`, `TAG` and `PLATFORM` make variables.

| Argument | Default | Meaning |
|---|---|---|
| `BIOFORMATS_VERSION` | `8.5.0` | Bio-Formats release |
| `OPENSLIDE_BIN_VERSION` | `4.0.1.2` | [openslide-bin](https://github.com/openslide/openslide-bin) release |
| `RCLONE_VERSION` | `1.76.1` | rclone release |
| `JAVA_VERSION` | `21` | JDK the Bio-Formats runtime is trimmed from |
| `COVERSLIP_REF` | `master` | coverslip branch, tag or commit |
| `ANONYMIZE_SLIDE_REF` | `master` | anonymize-slide branch, tag or commit |
| `PYTHON_IMAGE` | `python:3.14-slim-trixie` | base image |
| `POSDA_UID` | `1000` | uid of the `posda` user the container runs as |
| `POSDA_GID` | `2123` | gid of the `fakeposda` group |

coverslip and anonymize-slide follow `master`, so a rebuild picks up new
commits. Pin a commit for a reproducible image:

```sh
make build BUILD_ARGS="--build-arg COVERSLIP_REF=<sha>"
```

## Design

The base is Debian slim rather than Alpine because coverslip's binary
dependencies (imagecodecs, numpy) only ship glibc wheels. Compilers and the
JDK stay in throwaway build stages; the final image is about 665 MB.

- **Java** is a `jlink`-trimmed runtime, roughly a third the size of
  Debian's JRE package.
- **OpenSlide** is the official openslide-bin build, because Debian only
  packages 3.4.1 (2015). It bundles its dependencies into one library.
- **jpeglib** (a coverslip dependency) has no linux/arm64 wheel and its PyPI
  sdist ships no header files, so on non-amd64 platforms the same release is
  built from the upstream git tag. amd64 uses the wheel from `uv.lock`.

## Layout

| Path | Purpose |
|---|---|
| `Dockerfile` | the image |
| `Makefile` | `build`, `shell` and `push` targets |
| `bashrc` | prompt, aliases and the `wsi-tools` banner |
| `bin/` | `anonymize-slide` launcher, the OpenSlide 3.x command wrappers and `wsi-sshd` |
| `sshd_config` | sshd configuration used by `wsi-sshd` |

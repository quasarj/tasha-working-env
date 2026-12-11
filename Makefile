IMAGE ?= registry.dbmi.cloud/wsi-curation-tools
TAG ?= latest
# The image is deployed on amd64 hosts. On an arm64 machine (Apple Silicon)
# this builds and runs under emulation, which is slower but equivalent.
PLATFORM ?= linux/amd64

# Extra arguments for `docker build`, e.g.
#   make build BUILD_ARGS="--build-arg COVERSLIP_REF=<sha>"
BUILD_ARGS ?=

.PHONY: help build shell push

help:
	@echo "make build   build $(IMAGE):$(TAG) for $(PLATFORM)"
	@echo "make shell   open a shell in the image with the current directory at /work"
	@echo "make push    push $(IMAGE):$(TAG) to the registry"

build:
	docker build --platform $(PLATFORM) $(BUILD_ARGS) -t $(IMAGE):$(TAG) .

shell:
	docker run --rm -it --platform $(PLATFORM) -v "$(CURDIR):/work" $(IMAGE):$(TAG)

push:
	docker push $(IMAGE):$(TAG)

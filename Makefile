IMAGE ?= registry.dbmi.cloud/wsi-curation-tools
TAG ?= latest

# Extra arguments for `docker build`, e.g.
#   make build BUILD_ARGS="--build-arg COVERSLIP_REF=<sha>"
BUILD_ARGS ?=

.PHONY: help build shell push

help:
	@echo "make build   build $(IMAGE):$(TAG)"
	@echo "make shell   open a shell in the image with the current directory at /work"
	@echo "make push    push $(IMAGE):$(TAG) to the registry"

build:
	docker build $(BUILD_ARGS) -t $(IMAGE):$(TAG) .

shell:
	docker run --rm -it -v "$(CURDIR):/work" $(IMAGE):$(TAG)

push:
	docker push $(IMAGE):$(TAG)

build:
	docker buildx build -t flamme-builder --load --allow security.insecure .
	docker container rm -f flamme-builder-container || true
	docker create --rm --name flamme-builder-container flamme-builder sh
	docker cp flamme-builder-container:FLAMME.ISO FLAMME.ISO

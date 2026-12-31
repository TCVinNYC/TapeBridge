.PHONY: build test run package clean
build:
	./scripts/build.sh
test: build
	./scripts/test.sh
run: build
	open build/TapeBridge.app
package:
	./scripts/package.sh
clean:
	rm -rf build dist

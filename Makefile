.PHONY: build run test clean

build:
	./build.sh

run: build
	open "TimeTrace.app"

test:
	./test.sh

clean:
	rm -rf .build TimeTrace.app

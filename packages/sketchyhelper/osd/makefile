bin/sketchy_osd: osd.c ../sketchybar.h | bin
	clang -std=c99 -O3 -Wall -Wextra $< -framework CoreAudio -framework AudioToolbox -framework CoreGraphics -o $@

bin:
	mkdir -p bin

install: bin/sketchy_osd
	mkdir -p ${out}/bin
	cp bin/sketchy_osd ${out}/bin

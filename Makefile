NVIM ?= nvim

.PHONY: test benchmark

test:
	NVIM_LOG_FILE=/dev/null $(NVIM) --headless -u NONE -i NONE -l tests/run.lua

benchmark:
	NVIM_LOG_FILE=/dev/null $(NVIM) --headless -u NONE -i NONE -l tests/benchmark.lua

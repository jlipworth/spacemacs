TEST_DIR := $(shell dirname "$(realpath $(lastword $(MAKEFILE_LIST)))" \
	| sed 's/ /\\ /g')

LOAD_FILES = early-init.el init.el
UNIT_TEST_FILES = $(wildcard *-utest.el)
FUNC_TEST_FILES = $(wildcard *-ftest.el)

include ../../../../spacemacs.mk

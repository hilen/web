.DEFAULT_GOAL := test
include ../tooling/packages.mk

.PHONY: test
test: db
	"$(PACKAGE_COMPILER)" test .
	"$(PACKAGE_COMPILER)" test tests/integration
	"$(PACKAGE_COMPILER)" test tests/websocket
	"$(PACKAGE_COMPILER)" run tests/session
	"$(PACKAGE_COMPILER)" run tests/shorts_web

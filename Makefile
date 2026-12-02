# Automatic Houston Plugin Makefile
# Copyright (C) 2022 Josh Boudreau <jboudreau@45drives.com>
# 
# Automatic Houston Plugin Makefile is free software: you can redistribute it and/or modify it under the terms
# of the GNU General Public License as published by the Free Software Foundation, either version 3
# of the License, or (at your option) any later version.
# 
# Automatic Houston Plugin Makefile is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
# without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
# GNU General Public License for more details.
# 
# You should have received a copy of the GNU General Public License along with Automatic Houston Plugin Makefile.
# If not, see <https://www.gnu.org/licenses/>. 

# PLUGIN_SRCS is space-delimited list of subdirectories containg a plugin project.
# You can leave it empty for automatic detection based on directories containing a package.json file.
PLUGIN_SRCS=45drives-disks 45drives-motherboard 45drives-system 45drives-fan-controller
# For installing to a remote machine for testing with `make install-remote`
REMOTE_TEST_HOST=192.168.207.248
REMOTE_TEST_USER=root

# Restarts cockpit after install
RESTART_COCKPIT?=1

# When set to 1, JS is not minified
DEBUG?=0

# Run yarn upgrade or npm update for each pSroject before build
AUTO_UPGRADE_DEPS?=0

# Remove the files on remote server before rsyncS
REMOTE_TEST_REMOVE_BEFORE?=1

# USAGE
# installation:
# $ make
# # make install
# testing:
# $ make
# $ make install-local
# or
# $ make install-remote
################################
# Do not edit anything below

define greentext
	'\033[1;32m$(1)\033[0m'
endef
define cyantext
	'\033[1;96m$(1)\033[0m'
endef

ifeq ($(DEBUG),1)
BUILD_FLAGS=-- --minify false
endif

OUTPUTS:=$(addsuffix /dist/index.html, $(PLUGIN_SRCS))

VERSION_FILES:=$(addsuffix /src/version.js, $(PLUGIN_SRCS))
OS_PACKAGE_RELEASE?=built_from_source

default: $(VERSION_FILES) $(OUTPUTS)

all: default

.PHONY: default all install clean clean-all help install-local install-remote install houston-common bootstrap-yarn

bootstrap-yarn: .yarnrc.yml

.yarnrc.yml:
	./bootstrap.sh

houston-common/Makefile:
	git submodule update --init

houston-common: houston-common/Makefile bootstrap-yarn
	tmp=$$(mktemp); jq 'del(.packageManager)' houston-common/package.json > $$tmp && mv $$tmp houston-common/package.json
	$(MAKE) -C houston-common

$(VERSION_FILES): ./manifest.json
	echo 'export const pluginVersion = "$(shell jq -r '.version' ./manifest.json)-$(shell jq -r '.build_number' ./manifest.json)$(OS_PACKAGE_RELEASE)";' > $@

# build outputs
.SECONDEXPANSION:
$(OUTPUTS): %/dist/index.html: bootstrap-yarn houston-common $$(shell find '$$*' -type d \( -name node_modules -o -path '$$*/dist' -o -path '*node_modules*' \) -prune -o -type f -not \( -name .gitignore \) -print)
	@echo -e $(call cyantext,Building $*)
	yarn --cwd $* install
ifeq ($(AUTO_UPGRADE_DEPS),1)
	yarn upgrade --cwd $*
endif
	yarn --cwd $* run build $(BUILD_FLAGS)
	@echo -e $(call greentext,Done building $*)
	@echo

# system install, requires `systemctl restart cockpit.socket`
# runs plugin-install-* for each plugin
.SECONDEXPANSION:
install install-local install-remote: default $$(addprefix plugin-$$@-, $$(PLUGIN_SRCS)) system-files-$$@
ifeq ($(RESTART_COCKPIT), 1)
ifndef DESTDIR
	$(SSH) systemctl stop cockpit.socket
	$(SSH) systemctl start cockpit.socket
endif
endif

REMOTE_RSYNC_FLAGS=--no-p --no-o --no-g --omit-dir-times -E

install-remote : SSH=ssh $(REMOTE_TEST_USER)@$(REMOTE_TEST_HOST)


plugin-install-% plugin-install-local-% plugin-install-remote-%:
	@echo -e $(call cyantext,Installing $*)
	@echo Creating install directory
	$(SSH) mkdir -p $(DESTDIR)$(INSTALL_PREFIX)/$*$(INSTALL_SUFFIX)
	@echo
	@echo Copying files
	@test -z "$(SSH)" && \
		sh -c 'umask 022; cp -rf --no-preserve=ownership,context "$$1"/dist/* "$$2"' _ "$*" "$(DESTDIR)$(INSTALL_PREFIX)/$*$(INSTALL_SUFFIX)" || \
		rsync -avh $(REMOTE_RSYNC_FLAGS) $*/dist/* $(REMOTE_TEST_USER)@$(REMOTE_TEST_HOST):$(DESTDIR)$(INSTALL_PREFIX)/$*$(INSTALL_SUFFIX) $(DELFLAG)
	@echo -e $(call greentext,Done installing $*)
	@echo

plugin-install-% : INSTALL_PREFIX?=/usr/share/cockpit

plugin-install-local-% : INSTALL_PREFIX=$(HOME)/.local/share/cockpit
plugin-install-local-% : INSTALL_SUFFIX=-test

plugin-install-remote-% : INSTALL_PREFIX=/usr/share/cockpit
plugin-install-remote-% : INSTALL_SUFFIX=
plugin-install-remote-% : SSH=ssh $(REMOTE_TEST_USER)@$(REMOTE_TEST_HOST)
plugin-install-remote-% : DELFLAG=--delete

system-files-install:
	-sh -c 'umask 022; if [ -d system_files ]; then cp -rf --no-preserve=ownership,context system_files/. "$(DESTDIR)/"; fi'

system-files-install-local:
	-sh -c 'umask 022; if [ -d system_files ]; then cp -rf --no-preserve=ownership,context system_files/. "$(DESTDIR)/"; fi'

system-files-install-remote:
	-rsync -avh $(REMOTE_RSYNC_FLAGS) system_files/* $(REMOTE_TEST_USER)@$(REMOTE_TEST_HOST):$(DESTDIR)/


clean: FORCE
	rm $(dir $(OUTPUTS)) -rf

clean-all: clean FORCE
	rm .yarnrc.yml .yarn/ -rf
	find . -name node_modules -type d -exec rm -rf {} \; -prune

help:
	@echo 'make usage'
	@echo
	@echo 'building:'
	@echo '    make'
	@echo
	@echo 'installation:'
	@echo '    make install [RESTART_COCKPIT=1]' 
	@echo
	@echo 'testing:'
	@echo '    make install-local [RESTART_COCKPIT=1]'
	@echo 'or'
	@echo '    make install-remote [RESTART_COCKPIT=1]'
	@echo
	@echo 'build cleanup:'
	@echo '    make clean'

FORCE:
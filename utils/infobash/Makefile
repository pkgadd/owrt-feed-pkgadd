#
# Copyright (C) 2018-2019 Stefan Lippers-Hollmann <s.l-h@gmx.de>
#
# This is free software, licensed under the ISC License.
#

include $(TOPDIR)/rules.mk
include $(INCLUDE_DIR)/version.mk

PKG_NAME:=infobash
PKG_VERSION:=3.66
PKG_RELEASE:=1
PKG_MAINTAINER:=Stefan Lippers-Hollmann <s.l-h@gmx.de>

PKG_SOURCE_PROTO:=git
PKG_SOURCE_URL:=https://github.com/fullstory/infobash
PKG_SOURCE_VERSION:=3edf448876d979d98a78b298217a9f13c6867dac
PKG_MIRROR_HASH:=01e3f8301971589748b38ded55ddde33f63402ad1fea36ff11780d745981db05

PKG_LICENSE:=GPL-2.0-or-later
PKG_LICENSE_FILES:=debian/copyright
PKG_BUILD_PARALLEL:=1

include $(INCLUDE_DIR)/package.mk

define Package/infobash
  SECTION:=utils
  CATEGORY:=Utilities
  DEPENDS:=+bash +gawk +lscpu +pciutils
  TITLE:=System info script
  PKGARCH:=all
endef

define Package/infobash/description
  Infobash is a system information script for IRC (Internet Relay Chat) clients.
  A system information script can display all kinds of things about your
  hardware and software to users in a chatroom,  so they can help you diagnose
  problems, ... or just marvel at your system specs and kernel version ;)
  It was created to serve the need for a infoscript that isn't dependent on a
  particular irc client. Because most irc clients support the /exec command, a
  script that runs with /exec would be most portable.
endef

define Build/Compile
endef

define Package/infobash/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/infobash $(1)/usr/bin/
endef

$(eval $(call BuildPackage,infobash))

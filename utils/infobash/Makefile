#
# Copyright (C) 2018-2026 Stefan Lippers-Hollmann <s.l-h@gmx.de>
#
# This is free software, licensed under the ISC License.
#

include $(TOPDIR)/rules.mk
include $(INCLUDE_DIR)/version.mk

PKG_NAME:=infobash
PKG_VERSION:=3.68
PKG_RELEASE:=1
PKG_MAINTAINER:=Stefan Lippers-Hollmann <s.l-h@gmx.de>

PKG_SOURCE_PROTO:=git
PKG_SOURCE_URL:=https://github.com/fullstory/infobash
PKG_SOURCE_VERSION:=4cb81cac15faef7be8d63dc70b3115fbc520402c
PKG_MIRROR_HASH:=fb89c9b6232832837402ca7ae501238aec319e2b3fb9550b4ce797b173ef2597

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

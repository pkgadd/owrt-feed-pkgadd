#
# Copyright (C) 2026 Stefan Lippers-Hollmann <s.l-h@gmx.de>
#
# This is free software, licensed under the ISC License.
#

include $(TOPDIR)/rules.mk
include $(INCLUDE_DIR)/version.mk

PKG_NAME:=inxi
PKG_VERSION:=3.3.29
PKG_RELEASE:=1
PKG_MAINTAINER:=Stefan Lippers-Hollmann <s.l-h@gmx.de>

PKG_SOURCE_PROTO:=git
PKG_SOURCE_URL:=https://codeberg.org/smxi/inxi.git
PKG_SOURCE_VERSION:=d9941a4ed84fdc20737cc44e987a92d4cd0d8d5c
PKG_MIRROR_HASH:=1689fe62617e580e47d5c4e943edd538fc4bd43d254f784e587e482bf1ea24d9

PKG_LICENSE:=GPL-3.0-or-later
PKG_LICENSE_FILES:=LICENSE.TXT
PKG_BUILD_PARALLEL:=1

include $(INCLUDE_DIR)/package.mk

define Package/inxi
  SECTION:=utils
  CATEGORY:=Utilities
  DEPENDS:=+perl \
	   +perlbase-essential \
	   +perlbase-cwd \
	   +perlbase-xsloader \
	   +perlbase-data \
	   +perlbase-file \
	   +perlbase-getopt
  TITLE:=full featured system information script
  PKGARCH:=all
endef

define Package/inxi/description
  Inxi is a system information script that can display various things about
  your hardware and software to users in an IRC chatroom or support forum.
  It runs with the /exec command in most IRC clients.
endef

define Build/Compile
endef

define Package/inxi/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/inxi $(1)/usr/bin/
endef

$(eval $(call BuildPackage,inxi))

// Copyright 2026 The Pagy Browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#ifndef COMPONENTS_PAGY_EXTENSIONS_INSTALL_PAGE_H_
#define COMPONENTS_PAGY_EXTENSIONS_INSTALL_PAGE_H_

#include <optional>

#include "content/public/browser/web_ui_controller.h"
#include "content/public/browser/webui_config.h"
#include "url/gurl.h"
#include "url/origin.h"

namespace pagy_extensions {

inline constexpr char kInstallPageHost[] = "add-extension";
inline constexpr char kInstallPageUrl[] = "chrome://add-extension/";

// Name of the bookmark, the menu entry and the link on chrome://extensions.
inline constexpr char16_t kInstallPageTitle[] = u"Add extension";

// Returns true if our page started the download of an extension from the Chrome
// Web Store. Websites cannot do that, they would have another initiator.
bool IsInstallPageDownload(const std::optional<url::Origin>& initiator,
                           const GURL& url);

// chrome://add-extension: installs extensions by their link. The button in the
// Chrome Web Store itself does not work, it relies on background requests to
// Google.
class InstallPageUI : public content::WebUIController {
 public:
  explicit InstallPageUI(content::WebUI* web_ui);
  InstallPageUI(const InstallPageUI&) = delete;
  InstallPageUI& operator=(const InstallPageUI&) = delete;
  ~InstallPageUI() override;
};

class InstallPageUIConfig
    : public content::DefaultWebUIConfig<InstallPageUI> {
 public:
  InstallPageUIConfig();
};

}  // namespace pagy_extensions

#endif  // COMPONENTS_PAGY_EXTENSIONS_INSTALL_PAGE_H_

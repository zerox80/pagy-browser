// Copyright 2026 The mavi-browser Authors
// Use of this source code is governed by the MIT license in the LICENSE file.

#include "components/mavi_extensions/install_page.h"

#include <memory>
#include <string>
#include <string_view>
#include <utility>

#include "base/functional/bind.h"
#include "base/memory/ref_counted_memory.h"
#include "base/strings/string_util.h"
#include "base/values.h"
#include "components/mavi_extensions/install_page_resources.h"
#include "components/mavi_extensions/preferences.h"
#include "components/prefs/pref_service.h"
#include "components/user_prefs/user_prefs.h"
#include "content/public/browser/browser_context.h"
#include "content/public/browser/web_contents.h"
#include "content/public/browser/web_ui.h"
#include "content/public/browser/web_ui_data_source.h"
#include "content/public/browser/web_ui_message_handler.h"
#include "content/public/common/url_constants.h"

namespace mavi_extensions {

namespace {

PrefService* GetPrefs(content::WebUI* web_ui) {
  return user_prefs::UserPrefs::Get(
      web_ui->GetWebContents()->GetBrowserContext());
}

class InstallPageHandler : public content::WebUIMessageHandler {
 public:
  // content::WebUIMessageHandler:
  void RegisterMessages() override {
    web_ui()->RegisterMessageCallback(
        "setUpdatesEnabled",
        base::BindRepeating(&InstallPageHandler::SetUpdatesEnabled,
                            base::Unretained(this)));
  }

 private:
  void SetUpdatesEnabled(const base::ListValue& args) {
    if (args.size() == 1 && args[0].is_bool()) {
      GetPrefs(web_ui())->SetBoolean(kUpdateExtensions, args[0].GetBool());
    }
  }
};

void SendFile(PrefService* prefs,
              const std::string& path,
              content::WebUIDataSource::GotDataCallback callback) {
  std::string content;
  if (path == "page.css") {
    content = kPageCss;
  } else if (path == "page.js") {
    content = kPageJs;
  } else {
    content = kPageHtml;
    base::ReplaceFirstSubstringAfterOffset(
        &content, 0, "UPDATES_STATE",
        AreUpdatesEnabled(*prefs) ? "checked" : "");
  }
  std::move(callback).Run(
      base::MakeRefCounted<base::RefCountedString>(std::move(content)));
}

}  // namespace

bool IsInstallPageDownload(const std::optional<url::Origin>& initiator,
                           const GURL& url) {
  return initiator &&
         initiator->IsSameOriginWith(GURL(kInstallPageUrl)) &&
         url.SchemeIs(url::kHttpsScheme) &&
         url.host() == "clients2.google.com" &&
         url.path() == "/service/update2/crx";
}

InstallPageUI::InstallPageUI(content::WebUI* web_ui)
    : content::WebUIController(web_ui) {
  content::WebUIDataSource* source = content::WebUIDataSource::CreateAndAdd(
      web_ui->GetWebContents()->GetBrowserContext(), kInstallPageHost);
  // The preferences belong to the profile and outlive all of its pages.
  source->SetRequestFilter(
      base::BindRepeating([](const std::string& path) { return true; }),
      base::BindRepeating(&SendFile, base::Unretained(GetPrefs(web_ui))));
  web_ui->AddMessageHandler(std::make_unique<InstallPageHandler>());
}

InstallPageUI::~InstallPageUI() = default;

InstallPageUIConfig::InstallPageUIConfig()
    : DefaultWebUIConfig(content::kChromeUIScheme, kInstallPageHost) {}

}  // namespace mavi_extensions
